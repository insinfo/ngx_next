// The server applications of the locales of a localized application, each in
// its own isolate (ssr/locale_isolates.dart), behind the engine: the
// application of the locale of the URL renders (with its locale, its base
// href and the request context of the server), `/` is redirected by
// `Accept-Language`, an aborted request is not rendered, the errors of the
// rendering reach the server, a request goes on after the response of another
// is cancelled, and the body of a request reaches the application.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';

import 'dart:isolate';

import 'package:ngx_next/core.dart' show PendingTasks, inject;
import 'package:ngx_next/src/common/i18n/locale_data.dart' show LOCALE_ID;
import 'package:ngx_next/src/core/platform_tokens.dart' show REQUEST, REQUEST_CONTEXT, RESPONSE_INIT, ResponseInit;
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/render.dart' show provideServerRendering;
import 'package:ngx_next/src/router/router_library.dart' hide AbortController, AbortError, AbortSignal;
import 'package:ngx_next/src/ssr/app_engine.dart';
import 'package:ngx_next/src/ssr/engine_support.dart';
import 'package:ngx_next/src/ssr/fetch.dart';
import 'package:ngx_next/src/ssr/locale_isolates.dart';
import 'package:ngx_next/src/ssr/route_config.dart';
import 'package:ngx_next/src/ssr/server_application.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

/// Shows the locale of its application and the request context.
class LocalePage {
  final String text = '${inject<String>(LOCALE_ID)} ${inject<Object?>(REQUEST_CONTEXT, optional: true)}';
}

final class _LocalePageView extends ComponentView<LocalePage> {
  _LocalePageView(super.ref);

  @override
  void createView() {
    renderer.appendChild(hostElement, renderer.createText(ctx.text));
  }
}

const localePageNgDef =
    ComponentDef<LocalePage>(type: LocalePage, selector: 'app-locale', factory: LocalePage.new, template: _LocalePageView.new);

/// Fails while it is created.
class FailingPage {
  FailingPage() {
    throw StateError('the page failed');
  }
}

final class _FailingPageView extends ComponentView<FailingPage> {
  _FailingPageView(super.ref);

  @override
  void createView() {}
}

const failingPageNgDef =
    ComponentDef<FailingPage>(type: FailingPage, selector: 'app-failing', factory: FailingPage.new, template: _FailingPageView.new);

/// Answers the body of the request in a header of the response (read
/// before the application is stable).
class BodyPage {
  BodyPage() {
    final request = inject<Object?>(REQUEST, optional: true) as Request?;
    final responseInit = inject<ResponseInit?>(RESPONSE_INIT);
    inject<PendingTasks>(PendingTasks).run(() async {
      responseInit?.headers['X-Body'] = await request!.text();
    });
  }
}

final class _BodyPageView extends ComponentView<BodyPage> {
  _BodyPageView(super.ref);

  @override
  void createView() {}
}

const bodyPageNgDef =
    ComponentDef<BodyPage>(type: BodyPage, selector: 'app-body', factory: BodyPage.new, template: _BodyPageView.new);

AngularAppManifest _manifest(String locale) {
  const page = '<html><head><base href="/"></head><body><app-root></app-root></body></html>';
  Future<String> html() async => page.replaceFirst('<base href="/">', '<base href="/$locale/">');
  return AngularAppManifest(
    baseHref: '/$locale/',
    locale: locale,
    assets: {
      'index.server.html': ServerAsset(size: page.length, hash: '', text: html),
      'index.csr.html': ServerAsset(size: page.length, hash: '', text: html),
    },
    bootstrap: () async => ServerApplication(AppComponentNgDef, providers: [
      provideRouter([
        Route(path: 'home', component: localePageNgDef),
        Route(path: 'failing', component: failingPageNgDef),
        Route(path: 'body', component: bodyPageNgDef),
      ]),
      provideServerRendering(features: [withRoutes([const ServerRoute(path: '**', renderMode: RenderMode.server)])]),
    ]),
  );
}

void _fr(LocaleServerAppStart start) => runLocaleServerApp(start, locale: 'fr', manifest: () => _manifest('fr'));

void _de(LocaleServerAppStart start) => runLocaleServerApp(start, locale: 'de', manifest: () => _manifest('de'));

void _it(LocaleServerAppStart start) => runLocaleServerApp(start,
    locale: 'it',
    manifest: () => AngularAppManifest(
        baseHref: '/it/',
        locale: 'it',
        assets: _manifest('it').assets,
        bootstrap: () async => throw StateError('no server application')));

void main() {
  late AngularAppEngine engine;

  setUpAll(() {
    setAngularAppEngineManifest(AngularAppEngineManifest(
      basePath: '/',
      allowedHosts: const ['example.com'],
      supportedLocales: const {'fr': 'fr', 'de': 'de', 'it': 'it'},
      entryPoints: {
        'fr': () => spawnLocaleServerApp('fr', _fr),
        'de': () => spawnLocaleServerApp('de', _de),
        'it': () => spawnLocaleServerApp('it', _it),
      },
    ));
    engine = AngularAppEngine();
  });

  Future<Response?> handle(String path, {Map<String, String>? headers, Object? context, AbortSignal? signal}) =>
      engine.handle(Request('https://example.com$path', headers: headers == null ? null : Headers(headers), signal: signal),
          context);

  test('renders the application of the locale of the URL, in its isolate', () async {
    final fr = await handle('/fr/home', context: 'from the server');
    expect(fr!.status, 200);
    final frHtml = await fr.text();
    expect(frHtml, contains('<base href="/fr/">'));
    expect(frHtml, contains('<app-locale>fr from the server</app-locale>'));
    final de = await handle('/de/home', context: {'user': 42});
    expect(await de!.text(), contains('<app-locale>de {user: 42}</app-locale>'));
  });

  test('redirects / by Accept-Language', () async {
    final response = await handle('/', headers: {'Accept-Language': 'de-CH,de;q=0.9,fr;q=0.8'});
    expect(response!.status, 302);
    expect(response.headers.get('Location'), '/de');
    expect(response.headers.get('Vary'), 'X-Forwarded-Prefix, Accept-Language');
  });

  test('a URL of no route: null', () async {
    expect(await handle('/fr/unknown/page.png'), isNull);
  });

  test('an aborted request is not rendered', () async {
    final controller = AbortController()..abort();
    await expectLater(handle('/fr/home', signal: controller.signal),
        throwsA(isA<AbortError>().having((e) => e.message, 'message', contains('Request for: https://example.com/fr/home'))));
    // Aborted while it is rendered.
    final aborting = AbortController();
    final response = handle('/de/home', signal: aborting.signal);
    aborting.abort();
    await expectLater(response, throwsA(isA<AbortError>()));
  });

  test('an error of a page is a navigation error (null), the isolate goes on', () async {
    expect(await handle('/de/failing'), isNull);
    expect(await (await handle('/de/home'))!.text(), contains('<app-locale>de null</app-locale>'));
  });

  test('an error of the server application fails the request', () async {
    await expectLater(handle('/it/home'), throwsA(predicate((e) => '$e'.contains('no server application'))));
  });

  test('a cancelled response destroys its application, the others go on', () async {
    final response = await handle('/fr/home');
    final subscription = response!.body!.listen((_) {});
    await subscription.cancel();
    expect(await (await handle('/fr/home'))!.text(), contains('<app-locale>fr null</app-locale>'));
  });

  test('the body of a request reaches the application of its locale', () async {
    final request = Request('https://example.com/fr/body',
        method: 'POST', body: Stream.fromIterable([utf8.encode('hello '), utf8.encode('world')]));
    final response = await engine.handle(request);
    expect(response!.status, 200);
    expect(response.headers.get('X-Body'), 'hello world');
    await response.text();
  });

  test('a request context that cannot be sent fails the request', () async {
    // A receive port cannot be sent to another isolate.
    final port = ReceivePort();
    addTearDown(port.close);
    await expectLater(handle('/fr/home', context: port), throwsA(isA<ArgumentError>()));
    expect(await (await handle('/fr/home'))!.text(), contains('<app-locale>fr null</app-locale>'));
  });
}
