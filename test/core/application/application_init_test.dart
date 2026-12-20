// Port of angular/packages/core/test/application_init_spec.ts.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

const InjectionToken<String> _token = InjectionToken<String>('token');

void main() {
  registerTestBedHooks(setUp, tearDown);

  ApplicationInitStatus status([List<Object> providers = const []]) {
    TestBed.configureTestingModule(providers: providers);
    return TestBed.inject<ApplicationInitStatus>(ApplicationInitStatus);
  }

  test('is done without initializers', () async {
    final initStatus = status();
    expect(initStatus.done, isTrue);
    await initStatus.donePromise;
  });

  test('is done synchronously with synchronous initializers', () {
    var initialized = false;
    final initStatus = status([
      provideAppInitializer(() => initialized = true),
    ]);
    expect((initialized, initStatus.done), (true, true));
  });

  test('is done when the asynchronous initializers complete', () async {
    final (first, second) = (Completer<void>(), Completer<void>());
    final initStatus = status([
      provideAppInitializer(() => first.future),
      provideAppInitializer(() => second.future),
    ]);
    first.complete();
    await pumpEventQueue();
    expect(initStatus.done, isFalse);
    second.complete();
    await initStatus.donePromise;
    expect(initStatus.done, isTrue);
  });

  test('donePromise completes with the error of an initializer', () async {
    final initStatus = status([
      provideAppInitializer(() async => throw StateError('failed')),
    ]);
    await expectLater(initStatus.donePromise, throwsStateError);
    expect(initStatus.done, isFalse);
  });

  test('an initializer can inject', () {
    String? injected;
    status([
      const ValueProvider(_token, 'value'),
      provideAppInitializer(() {
        injected = inject<String>(_token);
      }),
    ]);
    expect(injected, 'value');
  });

  test('completes, and ignores late errors, when the injector is destroyed', () async {
    final initializer = Completer<void>();
    final initStatus = status([provideAppInitializer(() => initializer.future)]);
    expect(initStatus.done, isFalse);
    TestBed.resetTestingModule();
    await initStatus.donePromise;
    // An unhandled error would fail the test.
    initializer.completeError(StateError('late failure'));
    await pumpEventQueue();
    expect(initStatus.done, isFalse);
  });

  test('stops when an initializer destroys the injector', () async {
    var secondRan = false;
    late final EnvironmentInjector injector;
    injector = createEnvironmentInjector([
      const FactoryProvider(ApplicationInitStatus, ApplicationInitStatus.new),
      provideAppInitializer(() => injector.destroy()),
      provideAppInitializer(() => secondRan = true),
    ], TestBed.inject<EnvironmentInjector>(EnvironmentInjector));
    final initStatus = injector.get<ApplicationInitStatus>(ApplicationInitStatus)..runInitializers();
    await initStatus.donePromise;
    expect((secondRan, initStatus.done), (false, false));
  });
}
