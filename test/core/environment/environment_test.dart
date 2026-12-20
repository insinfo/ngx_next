// Platform, environment injectors and the DI tokens of the host element:
// port of cases of angular/packages/core/test/{platform,acceptance/di,
// di/inject_async,acceptance/authoring,application_config}_spec.ts.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

class _Idle implements IdleService {
  final Map<int, void Function()> callbacks = {};
  int? timeout;

  @override
  int requestOnIdle(void Function() callback, {int? timeout}) {
    this.timeout = timeout;
    callbacks[callbacks.length] = callback;
    return callbacks.length - 1;
  }

  @override
  void cancelOnIdle(int id) => callbacks.remove(id);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  Matcher throwsMessage(String message) => throwsA(predicate((e) => '$e'.contains(message), message));

  group('platform', () {
    tearDown(() {
      if (getPlatform() != null) destroyPlatform();
    });

    test('is created once, running its initializers in its injection context', () {
      const token = InjectionToken<String>('token');
      final log = <String>[];
      final create = createPlatformFactory(null, 'test', [
        const ValueProvider(token, 'value'),
        providePlatformInitializer(() => log.add(inject<String>(token))),
      ]);
      final platform = create();
      expect(create(), same(platform));
      expect(getPlatform(), same(platform));
      expect(log, ['value']);
      expect(() => createPlatformFactory(null, 'test')(), throwsMessage('NG0400'));
      expect(() => createPlatform(platform.injector), throwsMessage('NG0400'));
    });

    test('factories extend each other', () {
      const a = InjectionToken<String>('a');
      const b = InjectionToken<String>('b');
      final parent = createPlatformFactory(null, 'parent', [const ValueProvider(a, 'a')]);
      final platform = createPlatformFactory(parent, 'child', [const ValueProvider(b, 'b')])();
      expect((platform.injector.get<String>(a), platform.injector.get<String>(b)), ('a', 'b'));
    });

    test('calls its listeners when destroyed, once', () {
      final platform = createPlatformFactory(null, 'test')();
      var destroyed = 0;
      platform
        ..onDestroy(() => destroyed++)
        ..destroy();
      expect((destroyed, platform.destroyed, getPlatform()), (1, true, null));
      expect(platform.destroy, throwsMessage('NG0404'));
      expect(() => assertPlatform(PlatformRef), throwsMessage('NG0401'));
    });

    test('services provided in the platform belong to its injector', () {
      final fixture = TestBed.createComponent(UsesPlatformServiceNgDef);
      final platform = TestBed.inject<PlatformRef>(PlatformRef);
      expect(platform.injector.get<PlatformCounter>(PlatformCounter), same(fixture.componentInstance.counter));
      expect(platform.injector.get<String>(PLATFORM_ID), TestBed.inject<String>(PLATFORM_ID));
    });

    test('destroying it destroys its applications', () {
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      TestBed.inject<PlatformRef>(PlatformRef).destroy();
      expect(app.destroyed, isTrue);
    });
  });

  test('createEnvironmentInjector runs the initializers of its providers', () {
    const token = InjectionToken<String>('token');
    final log = <String>[];
    final parent = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
    final child = createEnvironmentInjector([
      makeEnvironmentProviders([const ValueProvider(token, 'child')]),
      provideEnvironmentInitializer(() => log.add(inject<String>(token))),
    ], parent, 'child');
    expect(log, ['child']);
    expect(child.get<ApplicationRef>(ApplicationRef), same(parent.get<ApplicationRef>(ApplicationRef)));
    expect(parent.get<String?>(token, optional: true), isNull);
  });

  test('mergeApplicationConfig keeps the order of the providers', () {
    const token = InjectionToken<String>('token');
    final config = mergeApplicationConfig(const [
      ApplicationConfig(providers: [ValueProvider(token, 'first')]),
      ApplicationConfig(providers: [ValueProvider(token, 'last')]),
    ]);
    expect(Injector.create(providers: config.providers).get<String>(token), 'last');
  });

  group('host element tokens', () {
    test('read the element of the directive, not its ancestors', () {
      final fixture = TestBed.createComponent(HostInfoAppNgDef)..detectChanges();
      expect([for (final i in fixture.componentInstance.infos()) (i.tag, i.type)],
          [('button', 'submit'), ('linearGradient', null), ('i', null), (null, null)]);
    });

    test('are required unless optional', () {
      expect(() => TestBed.createComponent(RequiresTypeAppNgDef),
          throwsMessage('No provider for HostAttributeToken type'));
      expect(() => TestBed.createComponent(RequiresTagAppNgDef), throwsMessage('HOST_TAG_NAME'));
    });
  });

  test('reflectComponentType', () {
    final mirror = reflectComponentType(ReflectedCompNgDef);
    expect((mirror.selector, mirror.type, mirror.isStandalone), ('reflected-comp', ReflectedComp, true));
    expect(mirror.inputs, [(propName: 'inputPropName', templateName: 'inputName', transform: null)]);
    expect(mirror.outputs, [(propName: 'outputPropName', templateName: 'outputName')]);
    expect(mirror.ngContentSelectors, ['*', 'content-selector-a']);
  });

  group('injectAsync', () {
    test('loads the dependency once, on demand', () async {
      var loads = 0;
      final get = TestBed.runInInjectionContext(() => injectAsync<LazyService>(() async {
            loads++;
            return LazyServiceNgInjectable;
          }));
      expect(loads, 0);
      // Not `providedIn` anything: it must be provided.
      await expectLater(get(), throwsMessage('No provider found for `LazyService`'));
      await expectLater(get(), throwsMessage('No provider found for `LazyService`'));
      expect(loads, 1);
    });

    test('returns the service of a token', () async {
      TestBed.configureTestingModule(providers: const [LazyServiceNgInjectable]);
      final get = TestBed.runInInjectionContext(() => injectAsync<LazyService>(() async => LazyService));
      final service = await get();
      expect(service.name, 'lazy');
      expect(await get(), same(service));
    });

    test('prefetches when the idle service says so', () async {
      final idle = _Idle();
      const token = InjectionToken<IdleService>('idle');
      TestBed.configureTestingModule(providers: [
        LazyServiceNgInjectable,
        ValueProvider(token, idle),
        provideIdleServiceWith(token),
      ]);
      var loads = 0;
      final get = TestBed.runInInjectionContext(() => injectAsync<LazyService>(() async {
            loads++;
            return LazyService;
          }, prefetch: () => onIdle(timeout: 5)));
      await pumpEventQueue();
      expect((loads, idle.timeout), (0, 5));
      idle.callbacks.values.single();
      await pumpEventQueue();
      expect(loads, 1);
      await get();
      expect(loads, 1);
    });
  });

  group('provideCheckNoChangesConfig', () {
    setUp(() => SilentComp.value_ = 0);

    test('exhaustive checks find changes of OnPush components', () {
      TestBed.configureTestingModule(providers: [provideCheckNoChangesConfig(exhaustive: true)]);
      final fixture = TestBed.createComponent(SilentAppNgDef)..detectChanges();
      SilentComp.value_ = 1;
      expect(fixture.detectChanges, throwsMessage('NG0100'));
    });

    test('are off by default', () {
      final fixture = TestBed.createComponent(SilentAppNgDef)..detectChanges();
      SilentComp.value_ = 1;
      fixture.detectChanges();
    });

    test('checks the application periodically with an interval', () async {
      final errors = <Object>[];
      TestBed.configureTestingModule(providers: [
        provideCheckNoChangesConfig(exhaustive: true, interval: 5),
        ValueProvider(ErrorHandler, _Errors(errors))
      ], rethrowApplicationErrors: false);
      final fixture = TestBed.createComponent(SilentAppNgDef)..detectChanges();
      TestBed.inject<ApplicationRef>(ApplicationRef).attachView(fixture.componentRef.rootView!);
      await fixture.whenStable();
      SilentComp.value_ = 1;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect('${errors.first}', contains('NG0100'));
    });

    test('an interval requires exhaustive checks', () {
      expect(() => provideCheckNoChangesConfig(exhaustive: false, interval: 1), throwsArgumentError);
    });
  });

  test('provideStabilityDebugging prints the open tasks', () async {
    final lines = <String>[];
    await runZoned(() async {
      fakeAsync(() {
        late void Function() remove;
        TestBed.configureTestingModule(providers: [
          provideAppInitializer(() => remove = inject<PendingTasks>(PendingTasks).add()),
          provideStabilityDebugging(),
        ]);
        TestBed.inject<ApplicationRef>(ApplicationRef);
        tick(8000);
        expect(lines, isEmpty);
        tick(2000);
        remove();
        flushMicrotasks();
      })();
    }, zoneSpecification: ZoneSpecification(print: (_, __, ___, line) => lines.add(line)));
    expect(lines.single, contains('did not stabilize within 9 seconds'));
    expect(lines.single, contains('environment_test.dart'));
  });

  test('isDevMode', () => expect(isDevMode(), isTrue));
}

class _Errors extends ErrorHandler {
  const _Errors(this.errors);
  final List<Object> errors;
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}
