// Port of angular/packages/core/test/test_bed_spec.ts (the parts that apply
// to ahead-of-time compiled standalone components: NgModule scoping and
// metadata overrides do not exist in ngx). Runs in the VM (server DOM) and
// in browsers (`dart test -p chrome test/testing`).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('TestBed', () {
    setUp(() {
      TestBed.resetTestingModule();
      TestBed.configureTestingModule(providers: [const ValueProvider(nameToken, 'World!')]);
    });

    test('should compile and render a component', () {
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      expect(textContentOf(hello.nativeElement), 'Hello World!');
    });

    test('should give access to the component instance', () {
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      expect(hello.componentInstance, isA<HelloWorld>());
    });

    test('should give the ability to query by css', () {
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      final greetingByCss = hello.debugElement.query(By.css('greeting-cmp'))!;
      expect(textContentOf(greetingByCss.nativeElement), 'Hello World!');
      expect(greetingByCss.componentInstance, isA<GreetingCmp>());
    });

    test('should give the ability to trigger the change detection', () {
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      final greetingByCss = hello.debugElement.query(By.css('greeting-cmp'))!;
      expect(textContentOf(greetingByCss.nativeElement), 'Hello World!');
      (greetingByCss.componentInstance! as GreetingCmp).name = 'TestBed!';
      hello.detectChanges();
      expect(textContentOf(greetingByCss.nativeElement), 'Hello TestBed!');
    });

    test('should give the ability to access property bindings on a node', () {
      final fixture = TestBed.createComponent(ComponentWithPropBindingsNgDef);
      fixture.detectChanges();
      final divElement = fixture.debugElement.query(By.css('div'))!;
      expect(divElement.properties['id'], 'one');
      expect(divElement.properties['title'], 'some title');
    });

    test('should give the ability to access interpolated properties on a node', () {
      final fixture = TestBed.createComponent(ComponentWithPropBindingsNgDef);
      fixture.detectChanges();
      final paragraphEl = fixture.debugElement.query(By.css('p'))!;
      expect(paragraphEl.properties['title'], '( some label - some title )');
      expect(paragraphEl.properties['id'], '[ some label ] [ some title ]');
    });

    test('should give access to the node injector', () {
      final fixture = TestBed.createComponent(HelloWorldNgDef);
      fixture.detectChanges();
      final injector = fixture.debugElement.query(By.css('greeting-cmp'))!.injector;
      // From the node injector.
      expect(injector.get<GreetingCmp>(GreetingCmp), isA<GreetingCmp>());
      // From the node injector, inherited from a parent node.
      expect(injector.get<HelloWorld>(HelloWorld), same(fixture.componentInstance));
      expect(injector.get<String>(nameToken), 'World!');
    });

    test('should give access to the node injector for root node', () {
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      final injector = hello.debugElement.injector;
      expect(injector.get<HelloWorld>(HelloWorld), same(hello.componentInstance));
      // From the module injector.
      expect(injector.get<String>(nameToken), 'World!');
    });

    test('should give the ability to query by directive', () {
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      final greetingByDirective = hello.debugElement.query(By.directive(GreetingCmp))!;
      expect(greetingByDirective.componentInstance, isA<GreetingCmp>());
    });

    test('allow to override a provider', () {
      TestBed.overrideProvider(nameToken, useValue: 'injected World!');
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      expect(textContentOf(hello.nativeElement), 'Hello injected World!');
    });

    test('uses the most recent provider override', () {
      TestBed.overrideProvider(nameToken, useValue: 'injected World!');
      TestBed.overrideProvider(nameToken, useValue: 'injected World a second time!');
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      expect(textContentOf(hello.nativeElement), 'Hello injected World a second time!');
    });

    test('overrides a providers in an array', () {
      TestBed.configureTestingModule(providers: [
        [const ValueProvider(nameToken, 'injected World!')]
      ]);
      TestBed.overrideProvider(nameToken, useValue: 'injected World a second time!');
      final hello = TestBed.createComponent(HelloWorldNgDef);
      hello.detectChanges();
      expect(textContentOf(hello.nativeElement), 'Hello injected World a second time!');
    });

    test('overrides providers declared by components', () {
      TestBed.overrideProvider(nameToken, useFactory: () => 'from a factory');
      final fixture = TestBed.createComponent(CmpWithProvidersNgDef);
      fixture.detectChanges();
      expect(textContentOf(fixture.nativeElement), 'Hello from a factory');
    });

    test('should not call ngOnDestroy for a service that was overridden', () {
      SimpleService.ngOnDestroyCalls = 0;
      TestBed.overrideProvider(SimpleService, useValue: FakeSimpleService());
      final fixture = TestBed.createComponent(CmpWithProvidersNgDef);
      fixture.detectChanges();

      final service = TestBed.inject<SimpleService>(SimpleService);
      expect(service.id, 2);

      fixture.destroy();
      // The original `ngOnDestroy` was not called.
      expect(SimpleService.ngOnDestroyCalls, 0);
    });

    test('allow to override multi provider', () {
      TestBed.configureTestingModule(providers: [
        const ValueProvider(multiToken, 'old provider', multi: true),
      ]);
      TestBed.overrideProvider(multiToken, useValue: <Object?>['new provider'], multi: true);
      final fixture = TestBed.createComponent(MultiTokenCompNgDef);
      expect(fixture.componentInstance.values, ['new provider']);
    });

    test('should throw errors in CD', () {
      final fixture = TestBed.createComponent(InitThrowsNgDef);
      expect(() => fixture.detectChanges(), throwsA(isA<StateError>()));
    });

    test('should not trigger change detection for ComponentA while calling TestBed.createComponent for ComponentB',
        () {
      CountingComp.checks = 0;
      final fixtureA = TestBed.createComponent(CountingCompNgDef);
      fixtureA.detectChanges();
      final checks = CountingComp.checks;
      expect(checks, greaterThan(0));
      TestBed.createComponent(OtherCompNgDef);
      expect(CountingComp.checks, checks);
    });

    test('getLastFixture returns the last created fixture', () {
      expect(() => TestBed.getLastFixture<Object?>(), throwsStateError);
      TestBed.createComponent(SimpleCmpNgDef);
      final last = TestBed.createComponent(HelloWorldNgDef);
      expect(TestBed.getLastFixture<HelloWorld>(), same(last));
    });

    test('cannot be configured once instantiated', () {
      TestBed.inject<String>(nameToken);
      expect(
          () => TestBed.configureTestingModule(providers: []),
          throwsA(isA<StateError>().having((e) => e.message, 'message',
              contains('Cannot configure the test module when the test module has already been instantiated'))));
      expect(() => TestBed.overrideProvider(nameToken, useValue: 'x'), throwsStateError);
    });
  });

  group('multi providers', () {
    setUp(() {
      TestBed.configureTestingModule(providers: [
        const ValueProvider(singleToken, 't1'),
        const ValueProvider(multiToken, 'valueFromModule', multi: true),
        const ValueProvider(multiToken, 'valueFromModule2', multi: true),
        const ValueProvider(multiToken, 'secondValueFromModule2', multi: true),
      ]);
    });

    test('is preserved when other provider is overridden', () {
      TestBed.overrideProvider(singleToken, useValue: '');
      expect(TestBed.inject<List<Object?>>(multiToken), hasLength(3));
    });

    test('overridden with an array', () {
      final overrideValue = <Object?>['override'];
      TestBed.overrideProvider(multiToken, useValue: overrideValue, multi: true);
      expect(TestBed.inject<List<Object?>>(multiToken), overrideValue);
    });
  });

  group('TestBed.inject', () {
    test('should be able to optionally inject a token', () {
      const token = InjectionToken<String>('TOKEN');
      expect(TestBed.inject<String?>(token, optional: true), isNull);
    });

    test('should be able to use skipSelf injection', () {
      const token = InjectionToken<String>('TOKEN');
      TestBed.configureTestingModule(providers: [const ValueProvider(token, 'from TestBed')]);
      expect(TestBed.inject<String>(token), 'from TestBed');
      expect(TestBed.inject<String?>(token, skipSelf: true, optional: true), isNull);
    });

    test('returns the TestBed for the TestBed token', () {
      expect(TestBed.inject<TestBedImpl>(TestBed), same(getTestBed()));
    });
  });

  test('should be able to call TestBed.runInInjectionContext in tests', () {
    String functionThatUsesInject() => '${inject<SimpleService>(SimpleService).id}';
    expect(TestBed.runInInjectionContext(functionThatUsesInject), '1');
  });

  test('TestBed.execute injects the tokens', () {
    TestBed.configureTestingModule(providers: [const ValueProvider(nameToken, 'n')]);
    expect(TestBed.execute([nameToken, SimpleService], (String n, SimpleService s) => '$n${s.id}'), 'n1');
  });

  test('withModule configures the test module', () async {
    await withModule(const TestModuleMetadata(providers: [ValueProvider(nameToken, 'with module')]), () {
      expect(TestBed.inject<String>(nameToken), 'with module');
    })();
  });

  group('TestBed.tick', () {
    test('should update fixtures with zoneless', () async {
      final fixture = TestBed.createComponent(Thing1NgDef);
      await fixture.whenStable();
      expect(textContentOf(fixture.nativeElement), '1');
      fixture.componentInstance.state.set(2);
      TestBed.tick();
      expect(textContentOf(fixture.nativeElement), '2');
    });

    test('should update fixtures without autoDetect', () {
      TestBed.configureTestingModule(providers: [const ValueProvider(ComponentFixtureAutoDetect, false)]);
      final fixture = TestBed.createComponent(Thing1NgDef);
      expect(textContentOf(fixture.nativeElement), ''); // Change detection did not run yet.
      fixture.componentInstance.state.set(2);
      TestBed.tick();
      expect(textContentOf(fixture.nativeElement), '2');
    });

    test('flushEffects runs root effects', () {
      final log = <int>[];
      final value = signal(1);
      TestBed.runInInjectionContext(() => effect((_) => log.add(value())));
      TestBed.flushEffects();
      expect(log, [1]);
      value.set(2);
      TestBed.flushEffects();
      expect(log, [1, 2]);
    });
  });

  group('inferTagName', () {
    test('should not infer the tag name of the root component by default', () {
      final fixture = TestBed.createComponent(TagSelectorCompNgDef);
      expect(tagNameOf(fixture.nativeElement), 'div');
    });

    test('should be able to opt into inferring the tag of the root component from the selector', () {
      final fixture = TestBed.createComponent(TagSelectorCompNgDef, inferTagName: true);
      expect(tagNameOf(fixture.nativeElement), 'my-test-comp');
    });

    test('should fall back to `div` if the test component does not have a tag selector', () {
      final fixture = TestBed.createComponent(AttributeSelectorCompNgDef, inferTagName: true);
      expect(tagNameOf(fixture.nativeElement), 'div');
    });

    test('should fall back to `ng-component` if the test component does not have any selector', () {
      final fixture = TestBed.createComponent(NoSelectorCompNgDef, inferTagName: true);
      expect(tagNameOf(fixture.nativeElement), 'ng-component');
    });

    test('should be able to opt into inferring the tag name through configureTestingModule', () {
      TestBed.configureTestingModule(inferTagName: true);
      final fixture = TestBed.createComponent(PlainTagCompNgDef);
      expect(tagNameOf(fixture.nativeElement), 'my-test-comp');
    });

    test('should give precedence to inferTagName from createComponent over configureTestingModule', () {
      TestBed.configureTestingModule(inferTagName: true);
      final fixture = TestBed.createComponent(PlainTagCompNgDef, inferTagName: false);
      expect(tagNameOf(fixture.nativeElement), 'div');
    });
  });

  group('TestBed defer block behavior', () {
    setUp(TestBed.resetTestingModule);

    test('should default defer block behavior to playthrough', () {
      expect(getTestBed().getDeferBlockBehavior(), DeferBlockBehavior.playthrough);
    });

    test('should be able to configure defer block behavior', () {
      TestBed.configureTestingModule(deferBlockBehavior: DeferBlockBehavior.manual);
      expect(getTestBed().getDeferBlockBehavior(), DeferBlockBehavior.manual);
    });

    test('should reset the defer block behavior back to the default when TestBed is reset', () {
      TestBed.configureTestingModule(deferBlockBehavior: DeferBlockBehavior.manual);
      expect(getTestBed().getDeferBlockBehavior(), DeferBlockBehavior.manual);
      TestBed.resetTestingModule();
      expect(getTestBed().getDeferBlockBehavior(), DeferBlockBehavior.playthrough);
    });
  });

  group('TestBed module teardown', () {
    setUp(TestBed.resetTestingModule);

    test('should tear down the test module by default', () {
      expect(getTestBed().shouldTearDownTestingModule(), isTrue);
    });

    test('should be able to configure the teardown behavior', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: false));
      expect(getTestBed().shouldTearDownTestingModule(), isFalse);
    });

    test('should reset the teardown behavior back to the default when TestBed is reset', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: false));
      expect(getTestBed().shouldTearDownTestingModule(), isFalse);
      TestBed.resetTestingModule();
      expect(getTestBed().shouldTearDownTestingModule(), isTrue);
    });

    test('should destroy test module providers when test module teardown is enabled', () {
      SimpleService.ngOnDestroyCalls = 0;
      TestBed.configureTestingModule(
          providers: [const ValueProvider(nameToken, 'x')],
          teardown: const ModuleTeardownOptions(destroyAfterEach: true));
      TestBed.inject<SimpleService>(SimpleService);
      TestBed.createComponent(GreetingCmpNgDef);
      expect(SimpleService.ngOnDestroyCalls, 0);
      TestBed.resetTestingModule();
      expect(SimpleService.ngOnDestroyCalls, 1);
    });

    test('should remove the fixture root element from the DOM when module teardown is enabled', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: true));
      final fixture = TestBed.createComponent(SimpleCmpNgDef);
      final document = TestBed.inject<Object>(DOCUMENT);
      expect(querySelectorAll(document, '[id^=root]'), contains(fixture.nativeElement));
      TestBed.resetTestingModule();
      expect(querySelectorAll(document, '[id^=root]'), isNot(contains(fixture.nativeElement)));
    });

    test('should re-throw errors that were thrown during fixture cleanup', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: true));
      TestBed.createComponent(ThrowsOnDestroyCompNgDef);
      expect(
          () => TestBed.resetTestingModule(),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', '1 fixture threw errors during cleanup')));
    });

    test('should not interrupt fixture destruction if an error is thrown', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: true));
      for (var i = 0; i < 3; i++) {
        TestBed.createComponent(ThrowsOnDestroyCompNgDef);
      }
      expect(
          () => TestBed.resetTestingModule(),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', '3 fixtures threw errors during cleanup')));
    });

    test('should re-throw errors that were thrown during module teardown by default', () {
      TestBed.configureTestingModule(
          providers: [const ClassProvider(ThrowsOnDestroyService, ThrowsOnDestroyService.new)],
          teardown: const ModuleTeardownOptions(destroyAfterEach: true));
      TestBed.createComponent(UsesThrowingServiceNgDef);
      expect(() => TestBed.resetTestingModule(),
          throwsA(isA<StateError>().having((e) => e.message, 'message', 'oh no')));
    });

    test('should be able to opt out of rethrowing of errors coming from module teardown', () {
      TestBed.configureTestingModule(
          providers: [const ClassProvider(ThrowsOnDestroyService, ThrowsOnDestroyService.new)],
          teardown: const ModuleTeardownOptions(destroyAfterEach: true, rethrowErrors: false));
      TestBed.createComponent(UsesThrowingServiceNgDef);
      expect(() => TestBed.resetTestingModule(), returnsNormally);
    });

    test('should remove the styles associated with a test component when the test module is torn down', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: true));
      TestBed.createComponent(StyledComp1NgDef);
      TestBed.createComponent(StyledComp2NgDef);
      final document = TestBed.inject<Object>(DOCUMENT);
      final styleCountBefore = querySelectorAll(document, 'style').length;
      expect(styleCountBefore, greaterThan(0));
      TestBed.resetTestingModule();
      expect(querySelectorAll(document, 'style').length, lessThan(styleCountBefore));
    });

    test('should rethrow errors based on the default teardown behavior', () {
      expect(getTestBed().shouldRethrowTeardownErrors(), teardownTestingModuleOnDestroyDefault);
    });

    test('should rethrow errors if the option is omitted and test teardown is enabled', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: true));
      expect(getTestBed().shouldRethrowTeardownErrors(), isTrue);
    });

    test('should not rethrow errors if the option is omitted and test teardown is disabled', () {
      TestBed.configureTestingModule(teardown: const ModuleTeardownOptions(destroyAfterEach: false));
      expect(getTestBed().shouldRethrowTeardownErrors(), isFalse);
    });

    test('should rethrow errors if the option is enabled, but teardown is disabled', () {
      TestBed.configureTestingModule(
          teardown: const ModuleTeardownOptions(destroyAfterEach: false, rethrowErrors: true));
      expect(getTestBed().shouldRethrowTeardownErrors(), isTrue);
    });

    test('should not rethrow errors if the option is disabled, but teardown is enabled', () {
      TestBed.configureTestingModule(
          teardown: const ModuleTeardownOptions(destroyAfterEach: true, rethrowErrors: false));
      expect(getTestBed().shouldRethrowTeardownErrors(), isFalse);
    });
  });

  group('TestBed module `errorOnUnknownElements`', () {
    setUp(TestBed.resetTestingModule);

    test('should not throw based on the default behavior', () {
      expect(getTestBed().shouldThrowErrorOnUnknownElements(), throwOnUnknownElementsDefault);
    });

    test('should be able to configure the option', () {
      TestBed.configureTestingModule(errorOnUnknownElements: true);
      expect(getTestBed().shouldThrowErrorOnUnknownElements(), isTrue);
    });

    test('should reset the option back to the default when TestBed is reset', () {
      TestBed.configureTestingModule(errorOnUnknownElements: true);
      TestBed.resetTestingModule();
      expect(getTestBed().shouldThrowErrorOnUnknownElements(), isFalse);
    });
  });

  group('TestBed module `errorOnUnknownProperties`', () {
    setUp(TestBed.resetTestingModule);

    test('should not throw based on the default behavior', () {
      expect(getTestBed().shouldThrowErrorOnUnknownProperties(), throwOnUnknownPropertiesDefault);
    });

    test('should be able to configure the option', () {
      TestBed.configureTestingModule(errorOnUnknownProperties: true);
      expect(getTestBed().shouldThrowErrorOnUnknownProperties(), isTrue);
    });

    test('should reset the option back to the default when TestBed is reset', () {
      TestBed.configureTestingModule(errorOnUnknownProperties: true);
      TestBed.resetTestingModule();
      expect(getTestBed().shouldThrowErrorOnUnknownProperties(), isFalse);
    });
  });

  group('teardown hooks', () {
    TestBedImpl? previous;
    test('destroy the test module after each test', () {
      TestBed.inject<SimpleService>(SimpleService);
      expect(getTestBed().isTestModuleInstantiated, isTrue);
      previous = getTestBed();
    });

    test('(next test) starts with a fresh test module', () {
      expect(previous, same(getTestBed()));
      expect(getTestBed().isTestModuleInstantiated, isFalse);
    });
  });
}
