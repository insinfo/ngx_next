// Port of angular/packages/service-worker/test/provider_spec.ts.
//
// `navigator.serviceWorker` is a `MockServiceWorkerContainer` provided as
// `SERVICE_WORKER_CONTAINER` (its `registerCalls` replace the spy on
// `register`); `jasmine.clock()` is [FakeClock]. The "register" and
// "SwRegistrationOptions" groups bootstrap a real application
// (`createApplicationRef`); the "registrationStrategy" group mocks
// `ApplicationRef` as Angular does and runs the app initializers like
// `TestBed` does.
import 'dart:async';

import 'package:ngx_next/src/common/errors.dart' show RuntimeError;
import 'package:ngx_next/src/common/util/console.dart' as console;
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:ngx_next/src/service_worker/container.dart';
import 'package:ngx_next/src/service_worker/provider.dart';
import 'package:ngx_next/src/service_worker/testing/mock.dart';
import 'package:ngx_next/src/service_worker/update.dart';
import 'package:test/test.dart';

import 'fake_clock.dart';

const String provideServiceWorkerApi = 'provideServiceWorker';
const String serviceWorkerModuleApi = 'ServiceWorkerModule';

/// `readyToRegister` is a microtask (often via `Future.any`), so we wait
/// for it to execute by scheduling microtasks before running expectations.
Future<void> waitForReadyToRegister() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.value();
  }
}

const MockRegisterCall _defaultCall = (scriptUrl: 'sw.js', scope: null, updateViaCache: null, type: null);

/// A mocked `ApplicationRef` (`isStable` subject + `whenStable`).
class _FakeApplicationRef implements ApplicationRef {
  _FakeApplicationRef(this.isStableSub);
  final StreamController<bool> isStableSub;

  @override
  bool destroyed = false;

  @override
  Future<void> whenStable() => isStableSub.stream.firstWhere((stable) => stable);

  @override
  void onDestroy(void Function() cb) {}

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Creates an injector and runs its app initializers (`TestBed.inject()`).
EnvironmentInjector _initTestBed(List<Object> providers) {
  final injector = EnvironmentInjector(providers, Injector.nullInjector, scopes: const {'root', 'platform'});
  for (final init in injector.get<List<Object?>?>(APP_INITIALIZER, optional: true) ?? const []) {
    injector.runInContext(() => (init! as FutureOr<void> Function())());
  }
  return injector;
}

void main() {
  for (final apiFnName in [provideServiceWorkerApi, serviceWorkerModuleApi]) {
    EnvironmentProviders register(String script, [SwRegistrationOptions options = const SwRegistrationOptions()]) =>
        apiFnName == provideServiceWorkerApi
            ? provideServiceWorker(script, options)
            : ServiceWorkerModule.register(script, options);

    group(apiFnName, () {
      late MockServiceWorkerContainer container;
      ApplicationRef? app;
      List<MockRegisterCall> registerCalls() => container.registerCalls;

      setUp(() {
        container = MockServiceWorkerContainer();
      });

      tearDown(() {
        final a = app;
        app = null;
        if (a != null && !a.destroyed) a.destroy();
      });

      Future<ApplicationRef> bootstrap(List<Object> providers) async {
        final doc = SDocument();
        return app = await createApplicationRef(
          renderer: ServerRenderer(doc),
          platformId: 'browser',
          document: doc,
          providers: [ValueProvider(SERVICE_WORKER_CONTAINER, container), ...providers],
        );
      }

      Future<void> untilStable() => app!.whenStable();

      group('register', () {
        Future<void> configTestBed(SwRegistrationOptions options) async {
          await bootstrap([register('sw.js', options), const ValueProvider(PLATFORM_ID, 'browser')]);
          await untilStable();
          await waitForReadyToRegister();
        }

        T inject<T>(Object token) => app!.injector.get<T>(token);

        test('sets the registration options', () async {
          await configTestBed(const SwRegistrationOptions(
              enabled: true, scope: 'foo', updateViaCache: SwUpdateViaCache.all, type: SwWorkerType.classic));
          final options = inject<SwRegistrationOptions>(SwRegistrationOptions);
          expect(options.enabled, true);
          expect(options.scope, 'foo');
          expect(options.updateViaCache, SwUpdateViaCache.all);
          expect(options.type, SwWorkerType.classic);
          expect(options.registrationStrategy, isNull);
          expect(registerCalls(), [
            (scriptUrl: 'sw.js', scope: 'foo', updateViaCache: SwUpdateViaCache.all, type: SwWorkerType.classic),
          ]);
        });

        test('can disable the SW', () async {
          await configTestBed(const SwRegistrationOptions(enabled: false));
          expect(inject<SwUpdate>(SwUpdate).isEnabled, false);
          expect(registerCalls(), isEmpty);
        });

        test('can enable the SW', () async {
          await configTestBed(const SwRegistrationOptions(enabled: true));
          expect(inject<SwUpdate>(SwUpdate).isEnabled, true);
          expect(registerCalls(), [_defaultCall]);
        });

        test('can set updateViaCache', () async {
          await configTestBed(const SwRegistrationOptions(enabled: true, updateViaCache: SwUpdateViaCache.imports));
          expect(inject<SwUpdate>(SwUpdate).isEnabled, true);
          expect(registerCalls(), [
            (scriptUrl: 'sw.js', scope: null, updateViaCache: SwUpdateViaCache.imports, type: null),
          ]);
        });

        test('can set type', () async {
          await configTestBed(const SwRegistrationOptions(enabled: true, type: SwWorkerType.module));
          expect(inject<SwUpdate>(SwUpdate).isEnabled, true);
          expect(registerCalls(), [
            (scriptUrl: 'sw.js', scope: null, updateViaCache: null, type: SwWorkerType.module),
          ]);
        });

        test('defaults to enabling the SW', () async {
          await configTestBed(const SwRegistrationOptions());
          expect(inject<SwUpdate>(SwUpdate).isEnabled, true);
          expect(registerCalls(), [_defaultCall]);
        });

        test('catches and logs registration errors', () async {
          final consoleErrors = <String>[];
          final previousSink = console.consoleSink;
          console.consoleSink = (level, message) {
            if (level == 'error') consoleErrors.add(message);
          };
          addTearDown(() => console.consoleSink = previousSink);
          container.onRegister = (_) => Future.error('no reason');

          await configTestBed(const SwRegistrationOptions(enabled: true, scope: 'foo'));
          expect(consoleErrors, contains('NG05604: Service worker registration failed with: no reason'));
        });
      });

      group('SwRegistrationOptions', () {
        Future<void> configTestBed(SwRegistrationOptions providerOpts, [SwRegistrationOptions? staticOpts]) =>
            bootstrap([
              register('sw.js',
                  staticOpts ?? const SwRegistrationOptions(scope: 'static', updateViaCache: SwUpdateViaCache.all)),
              const ValueProvider(PLATFORM_ID, 'browser'),
              FactoryProvider(SwRegistrationOptions, () => providerOpts),
            ]);

        T inject<T>(Object token) => app!.injector.get<T>(token);

        test('sets the registration options (and overwrites those set via `provideServiceWorker()`', () async {
          await configTestBed(const SwRegistrationOptions(
              enabled: true, scope: 'provider', updateViaCache: SwUpdateViaCache.imports, type: SwWorkerType.module));
          await untilStable();
          final options = inject<SwRegistrationOptions>(SwRegistrationOptions);
          expect(options.enabled, true);
          expect(options.scope, 'provider');
          expect(options.updateViaCache, SwUpdateViaCache.imports);
          expect(options.type, SwWorkerType.module);
          await waitForReadyToRegister();
          expect(registerCalls(), [
            (
              scriptUrl: 'sw.js',
              scope: 'provider',
              updateViaCache: SwUpdateViaCache.imports,
              type: SwWorkerType.module
            ),
          ]);
        });

        test('can disable the SW', () async {
          await configTestBed(const SwRegistrationOptions(enabled: false), const SwRegistrationOptions(enabled: true));
          await untilStable();
          expect(inject<SwUpdate>(SwUpdate).isEnabled, false);
          expect(registerCalls(), isEmpty);
        });

        test('can enable the SW', () async {
          await configTestBed(const SwRegistrationOptions(enabled: true), const SwRegistrationOptions(enabled: false));
          await untilStable();
          expect(inject<SwUpdate>(SwUpdate).isEnabled, true);
          await waitForReadyToRegister();
          expect(registerCalls(), [_defaultCall]);
        });

        test('defaults to enabling the SW', () async {
          await configTestBed(const SwRegistrationOptions(), const SwRegistrationOptions(enabled: false));
          await untilStable();
          expect(inject<SwUpdate>(SwUpdate).isEnabled, true);
          await waitForReadyToRegister();
          expect(registerCalls(), [_defaultCall]);
        });

        group('registrationStrategy', () {
          late FakeClock clock;
          late _FakeApplicationRef appRef;
          EnvironmentInjector? testBed;

          setUp(() => clock = FakeClock());
          tearDown(() {
            final bed = testBed;
            testBed = null;
            if (bed != null && !bed.destroyed) bed.destroy();
          });

          StreamController<bool> configTestBedWithMockedStability([Object? strategy]) {
            final isStableSub = StreamController<bool>.broadcast(sync: true);
            appRef = _FakeApplicationRef(isStableSub);
            testBed = _initTestBed([
              register('sw.js'),
              ValueProvider(SERVICE_WORKER_CONTAINER, container),
              ValueProvider(ApplicationRef, appRef),
              const ValueProvider(PLATFORM_ID, 'browser'),
              FactoryProvider(SwRegistrationOptions, () => SwRegistrationOptions(registrationStrategy: strategy)),
            ]);
            return isStableSub;
          }

          test(
              'defaults to registering the SW when the app stabilizes (under 30s)',
              () => clock.run(() async {
                    final isStableSub = configTestBedWithMockedStability();
                    isStableSub.add(false);
                    clock.tick(20000);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    isStableSub.add(true);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'defaults to registering the SW after 30s if the app does not stabilize sooner',
              () => clock.run(() async {
                    configTestBedWithMockedStability();
                    clock.tick(29999);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    clock.tick(1);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW when the app stabilizes with `registerWhenStable:<timeout>`',
              () => clock.run(() async {
                    final isStableSub = configTestBedWithMockedStability('registerWhenStable:1000');
                    isStableSub
                      ..add(false)
                      ..add(false);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    isStableSub.add(true);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW after `timeout` if the app does not stabilize with `registerWhenStable:<timeout>`',
              () => clock.run(() async {
                    configTestBedWithMockedStability('registerWhenStable:1000');
                    clock.tick(999);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    clock.tick(1);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW asap (asynchronously) before the app stabilizes with `registerWhenStable:0`',
              () => clock.run(() async {
                    configTestBedWithMockedStability('registerWhenStable:0');

                    // Create a microtask.
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    clock.tick(0);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW only when the app stabilizes with `registerWhenStable:`',
              () => clock.run(() async {
                    final isStableSub = configTestBedWithMockedStability('registerWhenStable:');
                    isStableSub
                      ..add(false)
                      ..add(false);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    isStableSub.add(true);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW only when the app stabilizes with `registerWhenStable`',
              () => clock.run(() async {
                    final isStableSub = configTestBedWithMockedStability('registerWhenStable');
                    isStableSub
                      ..add(false)
                      ..add(false);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    isStableSub.add(true);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW immediatelly (synchronously) with `registerImmediately`',
              () => clock.run(() async {
                    configTestBedWithMockedStability('registerImmediately');
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW after the specified delay with `registerWithDelay:<delay>`',
              () => clock.run(() async {
                    configTestBedWithMockedStability('registerWithDelay:100000');
                    clock.tick(99999);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    clock.tick(1);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW asap (asynchronously) with `registerWithDelay:`',
              () => clock.run(() async {
                    configTestBedWithMockedStability('registerWithDelay:');

                    // Wait for microtasks.
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    clock.tick(0);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW asap (asynchronously) with `registerWithDelay`',
              () => clock.run(() async {
                    configTestBedWithMockedStability('registerWithDelay');

                    // Wait for microtasks.
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    clock.tick(0);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'registers the SW on first emitted value with observable factory function',
              () => clock.run(() async {
                    final registerSub = StreamController<void>.broadcast(sync: true);
                    final isStableSub = configTestBedWithMockedStability(() => registerSub.stream);
                    isStableSub.add(true);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    registerSub.add(null);
                    await waitForReadyToRegister();
                    expect(registerCalls(), [_defaultCall]);
                  }));

          test(
              'throws an error with unknown strategy',
              () => clock.run(() async {
                    expect(
                      () => configTestBedWithMockedStability('registerYesterday'),
                      throwsA(isA<RuntimeError>().having((e) => e.toString(), 'message',
                          'NG05600: Unknown ServiceWorker registration strategy: registerYesterday')),
                    );
                    expect(registerCalls(), isEmpty);
                  }));

          test(
              'should not register service worker if app was destroyed before it was ready to register',
              () => clock.run(() async {
                    final registerSub = StreamController<void>.broadcast(sync: true);
                    configTestBedWithMockedStability(() => registerSub.stream);
                    expect(registerCalls(), isEmpty);

                    // Given that the app is destroyed (e.g., by calling
                    // `ApplicationRef.destroy()`) before the `readyToRegister`
                    // future completes and `serviceWorker.register(...)` is
                    // called.
                    appRef.destroyed = true;
                    testBed!.destroy();
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);

                    // ngx_next: also when the strategy fires afterwards.
                    registerSub.add(null);
                    await waitForReadyToRegister();
                    expect(registerCalls(), isEmpty);
                  }));
        });
      });
    });
  }
}
