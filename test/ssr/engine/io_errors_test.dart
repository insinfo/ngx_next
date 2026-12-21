// The global error handlers of the server (port of
// angular-cli/packages/angular/ssr/node/src/errors.ts, 22.3.0, which has no
// spec): in the zone of runWithGlobalErrorHandlers, an error nobody handles
// is logged as `uncaughtException` once an AngularIoAppEngine is created,
// and goes to the enclosing zone before. A real HttpServer renders an
// application whose HTTP request gets HTML instead of JSON (the error has no
// callback) and one with an asynchronous error nobody handles: the pages are
// rendered, the errors logged, and the server goes on.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:ngx_next/core.dart' show inject;
import 'package:ngx_next/http.dart';
import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/router/router_library.dart' hide AbortController, AbortError, AbortSignal;
import 'package:ngx_next/src/ssr/app.dart' show destroyAngularServerApp;
import 'package:ngx_next/src/ssr/app_engine.dart';
import 'package:ngx_next/src/ssr/engine_support.dart';
import 'package:ngx_next/src/ssr/io.dart';
import 'package:ngx_next/src/ssr/io_errors.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:test/test.dart';

import 'testing_utils.dart';

/// Requests `/api/heroes` (answered with HTML) without an error callback.
class Heroes {
  Heroes() {
    inject<HttpClient>(HttpClient).get<Object?>('/api/heroes').listen((_) {});
  }
}

final class _HeroesView extends ComponentView<Heroes> {
  _HeroesView(super.ref);

  @override
  void createView() {
    renderer.appendChild(hostElement, renderer.createText('heroes'));
  }
}

const heroesNgDef = ComponentDef<Heroes>(type: Heroes, selector: 'app-heroes', factory: Heroes.new, template: _HeroesView.new);

/// Fails asynchronously: a future and a timer nobody handles.
class Failing {
  Failing() {
    unawaited(Future<void>.error(StateError('rejected while rendering')));
    Timer.run(() => throw StateError('thrown in a timer'));
  }
}

final class _FailingView extends ComponentView<Failing> {
  _FailingView(super.ref);

  @override
  void createView() {
    renderer.appendChild(hostElement, renderer.createText('failing'));
  }
}

const failingNgDef = ComponentDef<Failing>(type: Failing, selector: 'app-failing', factory: Failing.new, template: _FailingView.new);

void main() {
  final defaultSink = consoleSink;
  final errors = <String>[];

  setUp(() {
    errors.clear();
    consoleSink = (level, message) => level == 'error' ? errors.add(message) : defaultSink(level, message);
    resetNodeGlobalErrorHandlersForTesting();
  });
  tearDown(() {
    consoleSink = defaultSink;
    resetNodeGlobalErrorHandlersForTesting();
  });

  group('runWithGlobalErrorHandlers', () {
    /// Runs [body] in the zone of the handlers inside a zone that records
    /// the errors that reach it.
    Future<List<Object>> uncaught(void Function() body) async {
      final reached = <Object>[];
      final done = Completer<void>();
      runZonedGuarded(() {
        runWithGlobalErrorHandlers(body);
        Timer(const Duration(milliseconds: 20), done.complete);
      }, (error, _) => reached.add(error));
      await done.future;
      return reached;
    }

    test('leaves the errors to the enclosing zone until the handlers are attached', () async {
      final reached = await uncaught(() => Timer.run(() => throw StateError('boom')));
      expect(reached, [isA<StateError>()]);
      expect(errors, isEmpty);
    });

    test('logs the errors once the handlers are attached, as Angular does', () async {
      final reached = await uncaught(() {
        attachNodeGlobalErrorHandlers();
        unawaited(Future<void>.error(StateError('rejected')));
        Timer.run(() => throw StateError('thrown'));
      });
      expect(reached, isEmpty);
      expect(errors, hasLength(2));
      expect(errors[0], startsWith('uncaughtException Bad state: rejected\n'));
      expect(errors[1], startsWith('uncaughtException Bad state: thrown\n'));
      expect(nodeGlobalErrorHandlersAttached, isTrue);
    });

    test('creating an AngularIoAppEngine attaches them', () async {
      final reached = await uncaught(() {
        setAngularAppEngineManifest(AngularAppEngineManifest(
            allowedHosts: const [], entryPoints: const {}, basePath: '/', supportedLocales: const {'en-US': ''}));
        AngularIoAppEngine(null, const {});
        Timer.run(() => throw StateError('after the engine'));
      });
      expect(reached, isEmpty);
      expect(errors.single, startsWith('uncaughtException Bad state: after the engine\n'));
    });

    test('runs nested calls in the same zone', () {
      runWithGlobalErrorHandlers(() {
        final zone = Zone.current;
        expect(runWithGlobalErrorHandlers(() => Zone.current), same(zone));
      });
    });
  });

  group('a server rendering with errors nobody handles', () {
    late io.HttpServer server;
    late io.HttpClient client;

    Future<(int, String)> get(String path) async {
      final response = await (await client.get('127.0.0.1', server.port, path)).close();
      return (response.statusCode, await response.transform(utf8.decoder).join());
    }

    setUp(() async {
      setAngularAppEngineManifest(AngularAppEngineManifest(
        allowedHosts: const ['127.0.0.1'],
        entryPoints: {
          '': () async {
            setAngularAppTestingManifest(
              [Route(path: 'heroes', component: heroesNgDef), Route(path: 'failing', component: failingNgDef)],
              [ServerRoute(path: '**', renderMode: RenderMode.server)],
              extraProviders: [provideHttpClient()],
            );
            return angularServerAppEntryPoint();
          },
        },
        basePath: '/',
        supportedLocales: const {'en-US': ''},
      ));
      final started = Completer<io.HttpServer>();
      // The server of the application (Angular's server.ts), in the zone of
      // the program that `ngx build` generates.
      runWithGlobalErrorHandlers(() async {
        final engine = AngularIoAppEngine(null, const {});
        final httpServer = await io.HttpServer.bind(io.InternetAddress.loopbackIPv4, 0);
        started.complete(httpServer);
        await for (final request in httpServer) {
          unawaited(() async {
            if (request.uri.path.startsWith('/api/')) {
              // An HTML page where the application expects JSON.
              request.response.headers.contentType = io.ContentType.html;
              request.response.write('<!DOCTYPE html><html><body>Not the API</body></html>');
              await request.response.close();
              return;
            }
            final response = await engine.handle(request);
            if (response != null) return writeResponseToHttpResponse(response, request.response);
            request.response.statusCode = io.HttpStatus.notFound;
            await request.response.close();
          }());
        }
      });
      server = await started.future;
      client = io.HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await server.close(force: true);
      destroyAngularServerApp();
    });

    test('the API responding HTML: the page is rendered, the HTTP error logged', () async {
      final (status, html) = await get('/heroes');
      expect(status, 200);
      expect(html, contains('<app-root ng-server-context="ssr">'));
      expect(html, contains('heroes'));
      expect(errors, contains(startsWith('uncaughtException HttpErrorResponse')));
      expect(errors.join('\n'), contains('Http failure during parsing for http://127.0.0.1:${server.port}/api/heroes'));
      // The server goes on.
      expect((await get('/heroes')).$1, 200);
    });

    test('asynchronous errors nobody handles: the page is rendered, the errors logged', () async {
      final (status, html) = await get('/failing');
      expect(status, 200);
      expect(html, contains('failing'));
      // The timer may fire after the response.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(errors, contains(startsWith('uncaughtException Bad state: rejected while rendering\n')));
      expect(errors, contains(startsWith('uncaughtException Bad state: thrown in a timer\n')));
      expect((await get('/failing')).$1, 200);
    });
  });
}
