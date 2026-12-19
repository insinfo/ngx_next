// Port of angular/packages/common/http/test/resource_spec.ts, plus tests of
// the generic `resource()` (angular/packages/core/test/resource).
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_testing.dart';
import 'package:test/test.dart';

import 'test_util.dart';

/// Runs the scheduled effects (Angular's `TestBed.tick()`).
Future<void> tick() => Future<void>.delayed(Duration.zero);

void main() {
  late EnvironmentInjector injector;
  late HttpTestingController backend;
  late PendingTasksInternal tasks;

  setUp(() {
    tasks = PendingTasksInternal();
    injector = createInjector([provideHttpClient(), provideHttpClientTesting(), ValueProvider(PendingTasksInternal, tasks)]);
    backend = injector.get<HttpTestingController>(HttpTestingController);
  });

  group('httpResource', () {
    test('throws if used outside an injection context', () {
      expect(() => httpResource<Object?>((_) => '/data'),
          throwsA(predicate((e) => '$e'.contains('httpResource() can only be used within an injection context'))));
    });

    test('works inside an injection context', () async {
      final res = runInInjectionContext(injector, () => httpResource<Object?>((_) => '/data'));
      await tick();
      backend.expectOne('/data').flush('x');
      await tasks.whenStable();
      expect(res.value(), 'x');
    });

    test('sends a basic request', () async {
      final res = httpResource<Object?>((_) => '/data', injector: injector);
      expect(res.status(), ResourceStatus.loading);
      expect(res.isLoading(), isTrue);
      await tick();
      expect(tasks.hasPendingTasks, isTrue);
      backend.expectOne('/data').flush(<Object?>[]);
      await tasks.whenStable();
      expect(res.value(), <Object?>[]);
      expect(res.status(), ResourceStatus.resolved);
      expect(res.hasValue(), isTrue);
    });

    test('is reactive in its request URL', () async {
      final id = signal(0);
      final res = httpResource<Object?>((_) => '/data/${id()}', injector: injector);
      await tick();
      backend.expectOne('/data/0').flush(0);
      await tasks.whenStable();
      expect(res.value(), 0);

      id.set(1);
      expect(res.status(), ResourceStatus.loading);
      await tick();
      backend.expectOne('/data/1').flush(1);
      await tasks.whenStable();
      expect(res.value(), 1);
    });

    test('cancels the previous request when the URL changes', () async {
      final id = signal(0);
      httpResource<Object?>((_) => '/data/${id()}', injector: injector);
      await tick();
      final first = backend.expectOne('/data/0');
      id.set(1);
      await tick();
      expect(first.cancelled, isTrue);
      backend.expectOne('/data/1').flush(1);
      await tasks.whenStable();
    });

    test('does not make backend requests if the request is null', () async {
      final id = signal(0);
      final res = httpResource<Object?>((_) => id() != 1 ? '/data/${id()}' : null, injector: injector);
      await tick();
      backend.expectOne('/data/0').flush(0);
      await tasks.whenStable();
      expect(res.value(), 0);

      id.set(1);
      await tick();
      backend.verify();
      expect(res.status(), ResourceStatus.idle);
      expect(res.value(), isNull);
      await tasks.whenStable();
      backend.verify();

      id.set(2);
      await tick();
      backend.expectOne('/data/2').flush(2);
      await tasks.whenStable();
      expect(res.value(), 2);
    });

    test('supports the suite of HttpRequest APIs', () async {
      final res = httpResource.request<Object?>(
          (_) => HttpResourceRequest(
                url: '/data',
                method: 'POST',
                body: const {'message': 'Hello, backend!'},
                headers: HttpHeaders({'X-Special': 'true'}),
                params: HttpParams(fromObject: {'fast': 'yes'}),
                withCredentials: true,
                keepalive: true,
                cache: HttpRequestCache.forceCache,
                priority: HttpRequestPriority.high,
                mode: HttpRequestMode.cors,
                redirect: HttpRequestRedirect.follow,
                credentials: HttpRequestCredentials.include,
                integrity: 'sha256-abc123',
                referrer: 'https://example.com',
                referrerPolicy: HttpReferrerPolicy.strictOriginWhenCrossOrigin,
              ),
          injector: injector);
      await tick();
      final req = backend.expectOne('/data?fast=yes');
      final r = req.request;
      expect(r.method, 'POST');
      expect(r.body, {'message': 'Hello, backend!'});
      expect(r.headers.get('X-Special'), 'true');
      expect(r.withCredentials, isTrue);
      expect(r.keepalive, isTrue);
      expect(r.cache!.value, 'force-cache');
      expect(r.priority!.value, 'high');
      expect(r.mode!.value, 'cors');
      expect(r.redirect!.value, 'follow');
      expect(r.credentials!.value, 'include');
      expect(r.integrity, 'sha256-abc123');
      expect(r.referrer, 'https://example.com');
      expect(r.referrerPolicy!.value, 'strict-origin-when-cross-origin');
      req.flush(<Object?>[]);
      await tasks.whenStable();
      expect(res.value(), <Object?>[]);
    });

    test('passes all request parameters', () async {
      final ctxToken = HttpContextToken<String>(() => 'value');
      httpResource.request<Object?>(
          (_) => HttpResourceRequest(
                url: '/data',
                params: HttpParams(fromObject: {'fast': 'yes'}),
                headers: HttpHeaders({'X-Tag': 'alpha,beta'}),
                reportProgress: true,
                context: HttpContext().set(ctxToken, 'bar'),
                withCredentials: true,
                keepalive: true,
                transferCache: const HttpTransferCacheRequestOptions(includeHeaders: ['Y-Tag']),
                referrerPolicy: HttpReferrerPolicy.noReferrer,
                timeout: 1234,
                priority: HttpRequestPriority.high,
                integrity: 'sha256-abc123',
                mode: HttpRequestMode.cors,
                redirect: HttpRequestRedirect.follow,
                credentials: HttpRequestCredentials.include,
                cache: HttpRequestCache.noStore,
              ),
          injector: injector);
      await tick();
      final req = backend.expectOne('/data?fast=yes');
      final r = req.request;
      expect(r.headers.get('X-Tag'), 'alpha,beta');
      expect(r.responseType, same(HttpResponseType.json));
      expect(r.withCredentials, isTrue);
      expect(r.context.get(ctxToken), 'bar');
      expect(r.reportDownloadProgress, isTrue);
      expect(r.reportProgress, isFalse);
      expect(r.keepalive, isTrue);
      expect(r.transferCache!.includeHeaders, ['Y-Tag']);
      expect(r.timeout, 1234);
      expect(r.referrerPolicy!.value, 'no-referrer');
      expect(r.priority!.value, 'high');
      expect(r.integrity, 'sha256-abc123');
      expect(r.mode!.value, 'cors');
      expect(r.redirect!.value, 'follow');
      expect(r.credentials!.value, 'include');
      expect(r.cache!.value, 'no-store');
      req.flush(null);
      await tasks.whenStable();
    });

    test('returns response headers and status when resolved', () async {
      final res = httpResource<Object?>((_) => '/data', injector: injector);
      await tick();
      expect(res.headers(), isNull);
      backend.expectOne('/data').flush(<Object?>[], headers: HttpHeaders({'X-Special': '123'}));
      await tasks.whenStable();
      expect(res.value(), <Object?>[]);
      expect(res.headers()?.get('X-Special'), '123');
      expect(res.statusCode(), 200);
    });

    test('returns response headers and status when the request errored', () async {
      final res = httpResource<Object?>((_) => '/data', injector: injector);
      await tick();
      backend
          .expectOne('/data')
          .flush(<Object?>[], headers: HttpHeaders({'X-Special': '123'}), status: 429, statusText: 'Too many requests');
      await tasks.whenStable();
      expect(res.status(), ResourceStatus.error);
      expect((res.error()! as HttpErrorResponse).error, <Object?>[]);
      expect(res.headers()?.get('X-Special'), '123');
      expect(res.statusCode(), 429);
      expect(res.hasValue(), isFalse);
      expect(() => res.value(), throwsA(isA<ResourceValueError>()));
      expect(res.snapshot(), isA<ResourceErrorSnapshot<Object?>>());
    });

    test('supports progress events', () async {
      final res = httpResource.request<Object?>((_) => const HttpResourceRequest(url: '/data', reportProgress: true),
          injector: injector);
      await tick();
      final req = backend.expectOne('/data');
      expect(req.request.reportDownloadProgress, isTrue);
      expect(req.request.reportProgress, isFalse);
      req.event(const HttpDownloadProgressEvent(loaded: 100, total: 200));
      expect(res.progress()?.loaded, 100);
      expect(res.progress()?.total, 200);
      req.flush(<Object?>[]);
      await tasks.whenStable();
      expect(res.value(), <Object?>[]);
    });

    test('maps data to an arbitrary type', () async {
      final res = httpResource.request<String?>((_) => const HttpResourceRequest(url: '/data'),
          parse: (value) => jsonEncode(value), injector: injector);
      await tick();
      backend.expectOne('/data').flush([1, 2, 3]);
      await tasks.whenStable();
      expect(res.value(), '[1,2,3]');
    });

    test('parse errors put the resource in the error state', () async {
      final res =
          httpResource<int?>((_) => '/data', parse: (value) => throw const FormatException('bad'), injector: injector);
      await tick();
      backend.expectOne('/data').flush('x');
      await tasks.whenStable();
      expect(res.error(), isA<FormatException>());
    });

    test('supports an equality function', () async {
      final res = httpResource<Object?>((_) => '/data', equal: (a, b) => true, injector: injector);
      await tick();
      backend.expectOne('/data').flush(1);
      await tasks.whenStable();
      expect(res.value(), 1);
      res.value.set(5);
      // Equality blocked the write.
      expect(res.value(), 1);
    });

    test('requires a default value for non-nullable types', () {
      expect(() => httpResource<int>((_) => '/data', injector: injector), throwsArgumentError);
      final res = httpResource<int>((_) => '/data', defaultValue: 7, parse: (raw) => raw! as int, injector: injector);
      expect(res.value(), 7);
    });

    test('supports text responses', () async {
      final res = httpResource.text<String?>((_) => '/data', injector: injector);
      await tick();
      final req = backend.expectOne('/data');
      expect(req.request.responseType, same(HttpResponseType.text));
      req.flush('[1,2,3]');
      await tasks.whenStable();
      expect(res.value(), '[1,2,3]');
    });

    test('supports arrayBuffer responses', () async {
      final res = httpResource.arrayBuffer<Uint8List?>((_) => '/data', injector: injector);
      await tick();
      final buffer = Uint8List(3);
      backend.expectOne('/data').flush(buffer);
      await tasks.whenStable();
      expect(res.value(), same(buffer));
    });

    test('supports blob responses with a parse function', () async {
      final res =
          httpResource.blob<int>((_) => '/data', parse: (blob) => blob.size, defaultValue: -1, injector: injector);
      expect(res.value(), -1);
      await tick();
      backend.expectOne('/data').flush(HttpBlob(Uint8List(4)));
      await tasks.whenStable();
      expect(res.value(), 4);
    });

    test('sends a request on reload', () async {
      final res = httpResource<Object?>((_) => '/data', injector: injector);
      expect(res.reload(), isFalse); // still loading
      await tick();
      backend.expectOne('/data').flush(<Object?>[1]);
      await tasks.whenStable();
      expect(res.reload(), isTrue);
      expect(res.status(), ResourceStatus.reloading);
      // The previous value stays available while reloading.
      expect(res.value(), <Object?>[1]);
      await tick();
      backend.expectOne('/data').flush(<Object?>[2]);
      await tasks.whenStable();
      expect(res.value(), <Object?>[2]);
    });

    test('resets past request data when using set()', () async {
      final res = httpResource<Object?>((_) => '/data', injector: injector);
      await tick();
      backend.expectOne('/data').flush(<Object?>[]);
      await tasks.whenStable();
      res.set(<Object?>[1]);
      expect(res.status(), ResourceStatus.local);
      expect(res.value(), <Object?>[1]);
      expect(res.headers(), isNull);
      expect(res.progress(), isNull);
      expect(res.statusCode(), isNull);
    });

    test('supports chain', () async {
      final endpoint = resource<String?, Object?>(loader: (_) async => '/data', injector: injector);
      final res = httpResource<Object?>((ctx) => ctx.chain(endpoint), injector: injector);
      await tick();
      expect(res.status(), ResourceStatus.loading);
      await tick();
      await tick();
      backend.expectOne('/data').flush(<Object?>[]);
      await tasks.whenStable();
      expect(res.value(), <Object?>[]);
    });

    test('destroy() cancels the request and goes idle; injector destruction destroys it', () async {
      final res = httpResource<Object?>((_) => '/data', injector: injector);
      await tick();
      final req = backend.expectOne('/data');
      res.destroy();
      expect(req.cancelled, isTrue);
      expect(res.status(), ResourceStatus.idle);
      await tasks.whenStable();

      final child = EnvironmentInjector(const [], injector);
      final res2 = httpResource<Object?>((_) => '/data2', injector: child);
      await tick();
      final req2 = backend.expectOne('/data2');
      child.destroy();
      expect(req2.cancelled, isTrue);
      expect(res2.status(), ResourceStatus.idle);
    });

    test('cancels the subscription when the request emits synchronously', () async {
      var cancelled = false;
      final request = signal('/data/0');
      final inj = createInjector([
        ValueProvider(PendingTasksInternal, tasks),
        provideHttpClient([
          withInterceptors([
            (req, next) => Stream<HttpEvent<Object?>>.multi((c) {
                  c
                    ..addSync(HttpResponse<Object?>(body: request()))
                    ..closeSync();
                  c.onCancel = () => cancelled = true;
                }),
          ]),
        ]),
      ]);
      final res = httpResource<Object?>((_) => request(), injector: inj);
      await tick();
      await tasks.whenStable();
      expect(res.value(), '/data/0');
      expect(cancelled, isTrue);
    });

    test('a request that completes without a response errors', () async {
      final inj = createInjector([
        ValueProvider(PendingTasksInternal, tasks),
        provideHttpClient([
          withInterceptors([(req, next) => const Stream<HttpEvent<Object?>>.empty()])
        ]),
      ]);
      final res = httpResource<Object?>((_) => '/x', injector: inj);
      await tick();
      await tasks.whenStable();
      expect(res.error(), isA<RuntimeError>().having((e) => e.code, 'code', -991));
    });

    group('transfer cache integration', () {
      test('resolves synchronously with a value cached by the server', () async {
        final state = TransferState();
        final server = createInjector([
          ValueProvider(TransferState, state),
          provideHttpClient(),
          provideHttpClientTesting(),
          withHttpTransferCache(),
        ], platformId: 'server');
        final done = server.get<HttpClient>(HttpClient).get<Object?>('/data').first;
        server.get<HttpTestingController>(HttpTestingController).expectOne('/data').flush([1, 2, 3]);
        expect(await done, [1, 2, 3]);

        final client = createInjector([
          ValueProvider(TransferState, state),
          provideHttpClient(),
          provideHttpClientTesting(),
          withHttpTransferCache(),
        ]);
        final res =
            httpResource<List<Object?>?>((_) => '/data', parse: (raw) => raw! as List<Object?>, injector: client);
        expect(res.status(), ResourceStatus.resolved);
        expect(res.hasValue(), isTrue);
        expect(res.value(), [1, 2, 3]);
        await tick();
        client.get<HttpTestingController>(HttpTestingController).expectNone('/data');
      });

      test('does not evaluate the request during resource initialization', () {
        final inj = createInjector([provideHttpClient(), provideHttpClientTesting(), withHttpTransferCache()]);
        var evaluated = false;
        final res = httpResource<Object?>((_) {
          evaluated = true;
          return '/data';
        }, injector: inj);
        expect(evaluated, isFalse);
        res.status();
        expect(evaluated, isTrue);
      });
    });
  });

  group('resource', () {
    test('loads with a future loader and exposes the snapshot', () async {
      final id = signal(1);
      final res = resource<String?, int>(
          params: (_) => id(), loader: (p) async => 'item ${p.params}', injector: injector, debugName: 'item');
      expect(res.snapshot(), const ResourceValueSnapshot<String?>(ResourceStatus.loading, null));
      await tasks.whenStable();
      await tick();
      expect(res.value(), 'item 1');
      expect(res.snapshot(), const ResourceValueSnapshot<String?>(ResourceStatus.resolved, 'item 1'));
      id.set(2);
      await tick();
      await tasks.whenStable();
      expect(res.value(), 'item 2');
    });

    test('aborts the previous load when params change', () async {
      final id = signal(1);
      final signals = <ResourceAbortSignal>[];
      final completers = <Completer<String>>[];
      final res = resource<String?, int>(
          params: (_) => id(),
          loader: (p) {
            signals.add(p.abortSignal);
            final c = Completer<String>();
            completers.add(c);
            return c.future;
          },
          injector: injector);
      await tick();
      id.set(2);
      await tick();
      expect(signals[0].aborted, isTrue);
      expect(signals[0].reason, isA<ResourceAbortedException>());
      completers[0].complete('stale');
      completers[1].complete('fresh');
      await tasks.whenStable();
      await tick();
      expect(res.value(), 'fresh');
    });

    test('loader errors are reported, reload recovers', () async {
      var fail = true;
      final res =
          resource<int?, Object?>(loader: (p) async => fail ? throw StateError('boom') : 42, injector: injector);
      await tick();
      await tick();
      expect(res.status(), ResourceStatus.error);
      expect(res.error(), isA<StateError>());
      expect(res.isLoading(), isFalse);
      fail = false;
      expect(res.reload(), isTrue);
      // Reloading from an error state shows the default value.
      expect(res.value(), isNull);
      await tick();
      await tick();
      expect(res.value(), 42);
    });

    test('loaders receive the previous status', () async {
      final statuses = <ResourceStatus>[];
      final res = resource<int?, Object?>(
          loader: (p) async {
            statuses.add(p.previous.status);
            return 1;
          },
          injector: injector);
      await tick();
      await tick();
      res.reload();
      await tick();
      await tick();
      expect(statuses, [ResourceStatus.idle, ResourceStatus.resolved]);
    });

    test('params can signal idle and loading', () async {
      final mode = signal('idle');
      final res = resource<String?, String>(
          params: (_) {
            switch (mode()) {
              case 'idle':
                throw ResourceParamsStatus.idle;
              case 'loading':
                throw ResourceParamsStatus.loading;
              case 'error':
                throw StateError('params failed');
            }
            return mode();
          },
          loader: (p) async => p.params,
          injector: injector);
      expect(res.status(), ResourceStatus.idle);
      mode.set('loading');
      expect(res.status(), ResourceStatus.loading);
      mode.set('error');
      expect(res.status(), ResourceStatus.error);
      expect(res.error(), isA<StateError>());
      mode.set('value');
      await tick();
      await tick();
      expect(res.value(), 'value');
    });

    test('chain propagates dependency errors', () async {
      final dep = resource<int?, Object?>(loader: (_) async => throw StateError('dep'), injector: injector);
      final res =
          resource<int?, int>(params: (ctx) => ctx.chain(dep), loader: (p) async => p.params, injector: injector);
      await tick();
      await tick();
      expect(res.status(), ResourceStatus.error);
      expect(res.error(), isA<ResourceDependencyError>().having((e) => e.cause, 'cause', isA<StateError>()));
    });

    test('streaming resources update over time', () async {
      final values = signal<ResourceStreamItem<int>>(const ResourceStreamValue(1));
      final res = resource<int?, Object?>(stream: (_) => values, injector: injector);
      await tick();
      expect(res.value(), 1);
      values.set(const ResourceStreamValue(2));
      expect(res.value(), 2);
      values.set(ResourceStreamError(StateError('x')));
      expect(res.status(), ResourceStatus.error);
    });

    test('set/update enter the local state and update() uses the current value', () async {
      final res = resource<int, Object?>(loader: (_) async => 1, defaultValue: 0, injector: injector);
      await tick();
      await tick();
      res.update((v) => v + 10);
      expect(res.status(), ResourceStatus.local);
      expect(res.value(), 11);
      expect(res.asReadonly().value(), 11);
    });

    test('resources cannot be created in params', () {
      final res = resource<int?, int>(
          params: (_) => resource<int?, Object?>(loader: (_) async => 1, injector: injector).value() ?? 0,
          loader: (p) async => p.params,
          injector: injector);
      expect(() => res.status(), throwsA(isA<RuntimeError>().having((e) => e.code, 'code', 992)));
      // The scheduled load effect would hit the same fatal error.
      res.destroy();
    });

    test('argument validation', () {
      expect(() => resource<int?, Object?>(injector: injector), throwsArgumentError);
      expect(() => resource<int?, int>(loader: (_) async => 1, injector: injector), throwsArgumentError);
      expect(() => resource<int, Object?>(loader: (_) async => 1, injector: injector), throwsArgumentError);
    });
  });
}
