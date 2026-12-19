// Port of the interceptor and provider parts of
// angular/packages/common/http/test/provider_spec.ts.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_testing.dart';
import 'package:test/test.dart';

import 'test_util.dart';

HttpRequest<Object?> addTagToRequest(HttpRequest<Object?> req, String tag) {
  final prev = req.headers.get('X-Tag') ?? '';
  return req.clone(setHeaders: {'X-Tag': prev.isNotEmpty ? '$prev,$tag' : tag});
}

HttpInterceptorFn makeLiteralTagInterceptorFn(String tag) => (req, next) => next(addTagToRequest(req, tag));

HttpInterceptorFn makeOrderedTagInterceptorFn(String tag, List<String> order) => (req, next) {
      order.add('$tag:request');
      return next(addTagToRequest(req, tag)).map((event) {
        if (event is HttpResponse) order.add('$tag:response');
        return event;
      });
    };

HttpInterceptorFn makeTokenTagInterceptorFn(InjectionToken<String> tag) =>
    (req, next) => next(addTagToRequest(req, inject<String>(tag)));

class TagInterceptor implements HttpInterceptor {
  TagInterceptor(this.tag);
  final String tag;
  @override
  Stream<HttpEvent<Object?>> intercept(HttpRequest<Object?> req, HttpHandler next) =>
      next.handle(addTagToRequest(req, tag));
}

Object provideLegacyInterceptor(String tag) => ValueProvider(HTTP_INTERCEPTORS, TagInterceptor(tag), multi: true);

const InjectionToken<String> alpha = InjectionToken<String>('alpha');

void main() {
  group('provideHttpClient', () {
    test('configures HttpClient', () async {
      final s = setUpHttpTesting();
      final res = s.client.get('/test', responseType: HttpResponseType.text).first;
      s.backend.expectOne('/test').flush('');
      expect(await res, '');
    });

    test('does not use legacy interceptors by default', () async {
      final s = setUpHttpTesting([], [provideLegacyInterceptor('legacy')]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), isNull);
      req.flush('');
    });

    test('withInterceptorsFromDi() enables legacy interceptors', () {
      final s = setUpHttpTesting(
          [withInterceptorsFromDi()], [provideLegacyInterceptor('alpha'), provideLegacyInterceptor('beta')]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'alpha,beta');
      req.flush('');
    });

    test('legacy interceptors run once when withInterceptorsFromDi() is repeated', () {
      final s =
          setUpHttpTesting([withInterceptorsFromDi(), withInterceptorsFromDi()], [provideLegacyInterceptor('legacy')]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'legacy');
      req.flush('');
    });
  });

  group('interceptor functions', () {
    test('can be configured', () {
      final s = setUpHttpTesting([
        withInterceptors([makeLiteralTagInterceptorFn('alpha'), makeLiteralTagInterceptorFn('beta')])
      ]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'alpha,beta');
      req.flush('');
    });

    test('accepts multiple separate interceptor configs', () {
      final s = setUpHttpTesting([
        withInterceptors([makeLiteralTagInterceptorFn('alpha')]),
        withInterceptors([makeLiteralTagInterceptorFn('beta')]),
      ]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'alpha,beta');
      req.flush('');
    });

    test('can inject from the interceptor context', () {
      final s = setUpHttpTesting([
        withInterceptors([makeTokenTagInterceptorFn(alpha)])
      ], [
        const ValueProvider(alpha, 'alpha')
      ]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'alpha');
      req.flush('');
    });

    test('combine with legacy interceptors, before the legacy stack', () {
      final s = setUpHttpTesting([
        withInterceptors([makeLiteralTagInterceptorFn('functional')]),
        withInterceptorsFromDi(),
      ], [
        provideLegacyInterceptor('legacy')
      ]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'functional,legacy');
      req.flush('');
    });

    test('combine with legacy interceptors, after the legacy stack', () {
      final s = setUpHttpTesting([
        withInterceptorsFromDi(),
        withInterceptors([makeLiteralTagInterceptorFn('functional')]),
      ], [
        provideLegacyInterceptor('legacy')
      ]);
      s.client.get('/test', responseType: HttpResponseType.text).listen(null);
      final req = s.backend.expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'legacy,functional');
      req.flush('');
    });

    test('interceptors can transform responses', () async {
      final s = setUpHttpTesting([
        withInterceptors([
          (req, next) => next(req).map((e) => e is HttpResponse<Object?> ? e.clone<Object?>(body: '${e.body}!') : e),
        ]),
      ]);
      final res = s.client.get('/test', responseType: HttpResponseType.text).first;
      s.backend.expectOne('/test').flush('hi');
      expect(await res, 'hi!');
    });

    test('interceptors can short-circuit and retry', () async {
      var attempts = 0;
      final s = setUpHttpTesting([
        withInterceptors([
          (req, next) {
            if (req.url == '/cached') return Stream.value(HttpResponse<Object?>(body: 'cached'));
            return next(req);
          },
        ]),
      ]);
      expect(await s.client.get<Object?>('/cached').first, 'cached');
      s.backend.expectNone('/cached');

      // Retrying = listening to the cold stream again.
      final stream = s.client.get<Object?>('/flaky');
      Future<Object?> attempt() => stream.first.then<Object?>((v) => v, onError: (Object e) {
            attempts++;
            return attempts < 2 ? attempt() : Future<Object?>.error(e);
          });
      final res = attempt();
      s.backend.expectOne('/flaky').flush(null, status: 500, statusText: 'Error');
      await Future<void>.delayed(Duration.zero);
      s.backend.expectOne('/flaky').flush('ok');
      expect(await res, 'ok');
      expect(attempts, 1);
    });
  });

  group('JSONP support', () {
    test('is not enabled by default', () {
      final s = setUpHttpTesting();
      s.client.jsonp<Object?>('/test', 'callback').listen(null);
      // The request reaches the (testing) backend directly.
      s.backend.expectOne(const RequestMatch(method: 'JSONP')).flush(null);
    });

    test('is enabled when using withJsonpSupport()', () async {
      final s = setUpHttpTesting([withJsonpSupport()]);
      // On the VM the JSONP backend reports an error instead of hanging.
      await expectLater(
          s.client.jsonp<Object?>('https://example.com/test', 'callback').first, throwsA(isA<HttpErrorResponse>()));
      s.backend.expectNone(const RequestMatch(method: 'JSONP'));
    });
  });

  group('withRequestsMadeViaParent()', () {
    test('errors when combined with a backend override', () {
      for (final feature in [withFetch(), withXhr()]) {
        expect(
            () => provideHttpClient([withRequestsMadeViaParent(), feature]),
            throwsA(predicate((e) => '$e'.contains(
                'Configuration error: withRequestsMadeViaParent() cannot be combined with withFetch() or withXhr() '
                'in the same call to provideHttpClient().'))));
      }
    });

    for (final backend in ['fetch', 'xhr']) {
      group("given '$backend' backend", () {
        final common = backend == 'xhr' ? [withXhr()] : <HttpFeature>[];

        test('has independent HTTP setups if not explicitly specified', () async {
          final parent = createInjector([provideHttpClient(common), provideHttpClientTesting()]);
          final child = EnvironmentInjector([
            provideHttpClient(),
            withInterceptors([(req, next) => Stream.error(StateError('Request reached the "backend".'))]).providers,
          ], parent);
          await expectLater(child.get<HttpClient>(HttpClient).get<Object?>('/test').first, throwsStateError);
          parent.get<HttpTestingController>(HttpTestingController).verify();
        });

        test('connects child to parent configuration if specified', () {
          final parent = createInjector([provideHttpClient(common), provideHttpClientTesting()]);
          final child = EnvironmentInjector([
            provideHttpClient([withRequestsMadeViaParent()])
          ], parent);
          child.get<HttpClient>(HttpClient).get('/test', responseType: HttpResponseType.text).listen(null);
          parent.get<HttpTestingController>(HttpTestingController).expectOne('/test').flush('');
        });

        test('includes interceptors from both parent and child contexts', () {
          final parent = createInjector([
            provideHttpClient([
              ...common,
              withInterceptors([makeLiteralTagInterceptorFn('parent')])
            ]),
            provideHttpClientTesting(),
          ]);
          final child = EnvironmentInjector([
            provideHttpClient([
              withRequestsMadeViaParent(),
              withInterceptors([makeLiteralTagInterceptorFn('child')])
            ]),
          ], parent);
          child.get<HttpClient>(HttpClient).get('/test', responseType: HttpResponseType.text).listen(null);
          final req = parent.get<HttpTestingController>(HttpTestingController).expectOne('/test');
          expect(req.request.headers.get('X-Tag'), 'child,parent');
          req.flush('');
        });

        test('includes root interceptors in independent child contexts', () {
          final parent = createInjector([
            provideHttpClient(common),
            ValueProvider(HTTP_ROOT_INTERCEPTOR_FNS, makeLiteralTagInterceptorFn('root'), multi: true),
            provideHttpClientTesting(),
          ]);
          final child = EnvironmentInjector([
            provideHttpClient([
              withInterceptors([makeLiteralTagInterceptorFn('child')])
            ]),
            FactoryProvider(HttpBackend, () => inject<HttpBackend>(HttpBackend, skipSelf: true)),
          ], parent);
          child.get<HttpClient>(HttpClient).get('/test', responseType: HttpResponseType.text).listen(null);
          final req = parent.get<HttpTestingController>(HttpTestingController).expectOne('/test');
          expect(req.request.headers.get('X-Tag'), 'child,root');
          req.flush('');
        });

        test('runs root interceptors once in the parent request and response chain', () async {
          final order = <String>[];
          final parent = createInjector([
            provideHttpClient([
              ...common,
              withInterceptors([makeOrderedTagInterceptorFn('parent', order)])
            ]),
            ValueProvider(HTTP_ROOT_INTERCEPTOR_FNS, makeOrderedTagInterceptorFn('root', order), multi: true),
            provideHttpClientTesting(),
          ]);
          final child = EnvironmentInjector([
            provideHttpClient([
              withRequestsMadeViaParent(),
              withInterceptors([makeOrderedTagInterceptorFn('child', order)])
            ]),
          ], parent);
          final done = child.get<HttpClient>(HttpClient).get('/test', responseType: HttpResponseType.text).toList();
          final req = parent.get<HttpTestingController>(HttpTestingController).expectOne('/test');
          expect(req.request.headers.get('X-Tag'), 'child,parent,root');
          expect(order, ['child:request', 'parent:request', 'root:request']);
          req.flush('');
          await done;
          expect(order, [
            'child:request',
            'parent:request',
            'root:request',
            'root:response',
            'parent:response',
            'child:response',
          ]);
        });
      });
    }

    test('inherits root interceptors in independent child contexts', () {
      final parent = createInjector([
        provideHttpClient(),
        ValueProvider(HTTP_ROOT_INTERCEPTOR_FNS, makeLiteralTagInterceptorFn('root'), multi: true),
        provideHttpClientTesting(),
      ]);
      final child = EnvironmentInjector([
        provideHttpClient(),
        FactoryProvider(HttpBackend, () => inject<HttpBackend>(HttpBackend, skipSelf: true)),
      ], parent);
      child.get<HttpClient>(HttpClient).get('/test', responseType: HttpResponseType.text).listen(null);
      final req = parent.get<HttpTestingController>(HttpTestingController).expectOne('/test');
      expect(req.request.headers.get('X-Tag'), 'root');
      req.flush('');
    });
  });

  group('stability', () {
    for (final kind in ['functional', 'legacy']) {
      group('$kind interceptor', () {
        ({HttpClient client, PendingTasksInternal tasks}) configure(HttpInterceptorFn interceptor) {
          final tasks = PendingTasksInternal();
          final injector = createInjector([
            ValueProvider(PendingTasksInternal, tasks),
            if (kind == 'functional')
              provideHttpClient([
                withInterceptors([interceptor])
              ])
            else ...[
              provideHttpClient([withInterceptorsFromDi()]),
              ValueProvider(HTTP_INTERCEPTORS, _FnInterceptor(interceptor), multi: true),
            ],
          ]);
          return (client: injector.get<HttpClient>(HttpClient), tasks: tasks);
        }

        test('becomes stable after a synchronous interceptor error', () async {
          final error = StateError('interceptor failed');
          final s = configure((req, next) => throw error);
          await expectLater(s.client.get<Object?>('/test').first, throwsA(same(error)));
          await s.tasks.whenStable();
          expect(s.tasks.hasPendingTasks, isFalse);
        });

        test('becomes stable after a stream interceptor error', () async {
          final error = StateError('request failed');
          final s = configure((req, next) => Stream.error(error));
          await expectLater(s.client.get<Object?>('/test').first, throwsA(same(error)));
          expect(s.tasks.hasPendingTasks, isFalse);
        });

        test('remains unstable until the request completes', () async {
          final response = StreamController<HttpEvent<Object?>>();
          final s = configure((req, next) => response.stream);
          final values = <Object?>[];
          final done = Completer<void>();
          s.client.get<Object?>('/test').listen(values.add, onDone: done.complete);
          expect(s.tasks.hasPendingTasks, isTrue);
          response.add(HttpResponse<Object?>(body: 'response'));
          await Future<void>.delayed(Duration.zero);
          expect(s.tasks.hasPendingTasks, isTrue);
          await response.close();
          await done.future;
          await s.tasks.whenStable();
          expect(values, ['response']);
        });

        test('becomes stable after cancelling the request', () async {
          final response = StreamController<HttpEvent<Object?>>();
          final s = configure((req, next) => response.stream);
          final sub = s.client.get<Object?>('/test').listen(null);
          expect(s.tasks.hasPendingTasks, isTrue);
          await sub.cancel();
          await s.tasks.whenStable();
          expect(response.hasListener, isFalse);
        });
      });
    }

    test('requests made with provideHttpClientTesting() do not contribute to stability', () {
      final tasks = PendingTasksInternal();
      final s = setUpHttpTesting([], [ValueProvider(PendingTasksInternal, tasks)]);
      s.client.get<Object?>('/test').listen(null);
      expect(tasks.hasPendingTasks, isFalse);
      s.backend.expectOne('/test').flush('');
    });
  });

  group('signal tracking', () {
    test('signal reads in interceptors are not tracked by a calling reactive context', () {
      final interceptorSignal = signal(1);
      final s = setUpHttpTesting([
        withInterceptors([
          (req, next) {
            interceptorSignal();
            return next(req);
          },
        ]),
      ]);
      var runs = 0;
      final c = computed(() {
        runs++;
        s.client.get<Object?>('/test').listen(null);
        return runs;
      });
      expect(c(), 1);
      s.backend.expectOne('/test').flush('');
      interceptorSignal.set(2);
      expect(c(), 1);
      expect(runs, 1);
      s.backend.verify();
    });

    test('signal reads in legacy interceptors are not tracked either', () {
      final interceptorSignal = signal(1);
      final s = setUpHttpTesting([
        withInterceptorsFromDi()
      ], [
        ValueProvider(HTTP_INTERCEPTORS, _FnInterceptor((req, next) {
          interceptorSignal();
          return next(req);
        }), multi: true),
      ]);
      var runs = 0;
      final c = computed(() {
        runs++;
        s.client.get<Object?>('/test').listen(null);
        return runs;
      });
      c();
      s.backend.expectOne('/test').flush('');
      interceptorSignal.set(2);
      c();
      expect(runs, 1);
    });
  });
}

class _FnInterceptor implements HttpInterceptor {
  _FnInterceptor(this.fn);
  final HttpInterceptorFn fn;
  @override
  Stream<HttpEvent<Object?>> intercept(HttpRequest<Object?> req, HttpHandler next) => fn(req, next.handle);
}
