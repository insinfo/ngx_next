// Port of angular/packages/core/testing/src/test_bed.ts, the parts of
// test_bed_compiler.ts that build the test module, and test_hooks.ts.
//
// ngx compiles templates ahead of time, so TestBed creates components from
// their compiled definitions (`TestBed.createComponent(AppNgDef)`) and its
// test "module" is a test application: an [ApplicationRef] with the test
// platform's renderer and providers, the test module providers and the
// provider overrides.
//
// For the same reason `overrideComponent`, `overrideDirective` and
// `overridePipe` take another compiled definition instead of metadata, and
// there is no `overrideTemplate`.
import 'dart:async';

import '../common/location/testing/mock_platform_location.dart' show provideFakePlatformNavigation;
import '../core/animation/interfaces.dart' show ANIMATIONS_DISABLED;
import '../core/application_ref.dart';
import '../core/defer/defer.dart' show DEFER_BLOCK_CONFIG, DeferBlockBehavior, DeferBlockConfig;
import '../core/di/chained_injector.dart';
import '../core/di/injector.dart';
import '../core/di/injector.dart' as di show inject;
import '../core/view/dynamic_component.dart' show Binding, DirectiveWithBindings, createDynamicComponent;
import '../core/view/view.dart';
import '../core/zone/ng_zone.dart' show NgZone;
import '../compiler/directive_matching.dart' show CssSelector;
import 'component_fixture.dart';
import 'debug_element.dart' show activeTestRenderer;
import 'fake_async.dart' show resetFakeAsyncZone;
import 'platform_default.dart' if (dart.library.js_interop) 'platform_default_web.dart' show defaultTestPlatform;
import 'test_bed_common.dart';
import 'test_platform.dart';

/// Configures and creates the test application, and creates components for
/// tests (Angular's `TestBed`). The static members act on the shared
/// [TestBedImpl] instance ([getTestBed]).
///
/// ```dart
/// void main() {
///   registerTestBedHooks(setUp, tearDown);
///
///   test('renders', () {
///     TestBed.configureTestingModule(providers: [ValueProvider(apiUrl, '/api')]);
///     final fixture = TestBed.createComponent(HelloNgDef);
///     fixture.detectChanges();
///     expect(textContentOf(fixture.nativeElement), 'Hello');
///   });
/// }
/// ```
abstract final class TestBed {
  /// Initializes the test environment with [platform] (Angular's
  /// `TestBed.initTestEnvironment`). Optional: by default TestBed uses the
  /// server test platform in the VM and the browser one in browsers.
  static TestBedImpl initTestEnvironment(TestPlatform platform, [TestEnvironmentOptions? options]) =>
      TestBedImpl.instance..initTestEnvironment(platform, options);

  /// Resets the test environment set by [initTestEnvironment].
  static void resetTestEnvironment() => TestBedImpl.instance.resetTestEnvironment();

  /// Adds providers and options to the test module (Angular's
  /// `TestBed.configureTestingModule`). Must be called before the test
  /// module is instantiated (by [inject] or [createComponent]).
  static TestBedImpl configureTestingModule({
    List<Object> providers = const [],
    List<Object> imports = const [],
    ModuleTeardownOptions? teardown,
    bool? errorOnUnknownElements,
    bool? errorOnUnknownProperties,
    bool? rethrowApplicationErrors,
    DeferBlockBehavior? deferBlockBehavior,
    bool? inferTagName,
    bool? animationsEnabled,
  }) =>
      TestBedImpl.instance.configureTestingModule(TestModuleMetadata(
        providers: providers,
        imports: imports,
        teardown: teardown,
        errorOnUnknownElements: errorOnUnknownElements,
        errorOnUnknownProperties: errorOnUnknownProperties,
        rethrowApplicationErrors: rethrowApplicationErrors,
        deferBlockBehavior: deferBlockBehavior,
        inferTagName: inferTagName,
        animationsEnabled: animationsEnabled,
      ));

  /// Completes once the test application's asynchronous `APP_INITIALIZER`s
  /// are done. Templates are compiled ahead of time, so there is nothing to
  /// compile (Angular's `compileComponents`).
  static Future<void> compileComponents() => TestBedImpl.instance.compileComponents();

  /// Overrides the provider of [token] everywhere, including the providers
  /// of components and directives (Angular's `TestBed.overrideProvider`).
  /// Give [useValue] or [useFactory] (which may call `inject`). With
  /// [multi], the override replaces all the multi providers of [token].
  static TestBedImpl overrideProvider(Object token,
          {Object? useValue = _absent, Object? Function()? useFactory, bool multi = false}) =>
      TestBedImpl.instance.overrideProvider(token, useValue: useValue, useFactory: useFactory, multi: multi);

  /// Uses [replacement] wherever [component] is used: in templates, routes,
  /// dynamic creation and [createComponent] (Angular's
  /// `TestBed.overrideComponent` and `overrideTemplate`).
  ///
  /// Templates are compiled ahead of time, so the new metadata is given by
  /// another component, of a subclass of the overridden one (or a class
  /// implementing it):
  ///
  /// ```dart
  /// @Component(selector: 'user-card', template: 'stub of {{ name }}')
  /// class UserCardStub extends UserCard {}
  ///
  /// TestBed.overrideComponent(UserCardNgDef, UserCardStubNgDef);
  /// ```
  ///
  /// The component is still injected as the overridden class. Templates apply
  /// the host directives of the overridden component.
  static TestBedImpl overrideComponent(ComponentDef<Object?> component, ComponentDef<Object?> replacement) =>
      TestBedImpl.instance.overrideComponent(component, replacement);

  /// Uses [replacement], the directive of a subclass (or of a class
  /// implementing it), wherever [directive] is used (Angular's
  /// `TestBed.overrideDirective`). See [overrideComponent].
  ///
  /// The providers of [directive] are kept: override them with
  /// [overrideProvider].
  static TestBedImpl overrideDirective(DirectiveDef<Object?> directive, DirectiveDef<Object?> replacement) =>
      TestBedImpl.instance.overrideDirective(directive, replacement);

  /// Uses [replacement], the pipe of a subclass (or of a class implementing
  /// it), wherever [pipe] is used (Angular's `TestBed.overridePipe`). Both
  /// must be pure, or impure.
  static TestBedImpl overridePipe(PipeDef<Object?> pipe, PipeDef<Object?> replacement) =>
      TestBedImpl.instance.overridePipe(pipe, replacement);

  /// Gets [token] from the test application's injector (Angular's
  /// `TestBed.inject`). `TestBed.inject<TestBedImpl>(TestBed)` returns the
  /// TestBed itself.
  static T inject<T>(Object token, {bool optional = false, bool self = false, bool skipSelf = false}) =>
      TestBedImpl.instance.inject<T>(token, optional: optional, self: self, skipSelf: skipSelf);

  /// Runs [fn] in the injection context of the test application.
  static R runInInjectionContext<R>(R Function() fn) => TestBedImpl.instance.runInInjectionContext(fn);

  /// Calls [fn] with the values of [tokens] (Angular's `TestBed.execute`).
  static Object? execute(List<Object> tokens, Function fn) => TestBedImpl.instance.execute(tokens, fn);

  /// Creates [component] in a new root element and returns its fixture
  /// (Angular's `TestBed.createComponent`). Change detection does not run
  /// synchronously: call `fixture.detectChanges()` or await
  /// `fixture.whenStable()`.
  ///
  /// [bindings] bind the inputs and outputs of the component (see
  /// `inputBinding`).
  static ComponentFixture<C> createComponent<C>(ComponentDef<C> component,
          {bool? inferTagName, List<Binding> bindings = const []}) =>
      TestBedImpl.instance.createComponent(component, inferTagName: inferTagName, bindings: bindings);

  /// Creates [directive] on a new root element and returns its fixture
  /// (Angular's `TestBed.createDirective`). The element is named after the
  /// selector of the directive, or [tagName], required when the selector has
  /// no element name or several. [bindings] bind the inputs and outputs of
  /// the directive.
  static DirectiveFixture<D> createDirective<D>(DirectiveDef<D> directive,
          {String? tagName, List<Binding> bindings = const []}) =>
      TestBedImpl.instance.createDirective(directive, tagName: tagName, bindings: bindings);

  /// The last fixture created by [createComponent].
  static ComponentFixture<C> getLastFixture<C>() => TestBedImpl.instance.getLastFixture<C>();

  /// Destroys the fixtures and the test module, and clears the
  /// configuration (Angular's `TestBed.resetTestingModule`).
  static TestBedImpl resetTestingModule() => TestBedImpl.instance.resetTestingModule();

  /// Runs an application tick that includes every fixture (Angular's
  /// `TestBed.tick`).
  static void tick() => TestBedImpl.instance.tick();

  /// Runs the pending root effects (Angular's `TestBed.flushEffects`, an
  /// alias of [tick]).
  static void flushEffects() => TestBedImpl.instance.tick();

  /// The test platform.
  static TestPlatform get platform => TestBedImpl.instance.platform;
}

/// The shared TestBed instance (Angular's `getTestBed`).
TestBedImpl getTestBed() => TestBedImpl.instance;

/// Registers TestBed's cleanup with the test framework: pass
/// package:test's `setUp` and `tearDown` (Angular installs global
/// `beforeEach` / `afterEach` hooks when its testing bundle loads).
///
/// The test module and its fixtures are destroyed after each test, or
/// before the next one with `teardown: ModuleTeardownOptions(destroyAfterEach:
/// false)`; the fakeAsync zone is reset at the same time.
void registerTestBedHooks(
    void Function(dynamic Function() body) setUp, void Function(dynamic Function() body) tearDown) {
  setUp(getCleanupHook(false));
  tearDown(getCleanupHook(true));
}

/// The cleanup run before (`expectedTeardownValue: false`) or after (true)
/// each test (Angular's `getCleanupHook`).
void Function() getCleanupHook(bool expectedTeardownValue) => () {
      final testBed = TestBedImpl.instance;
      if (testBed.shouldTearDownTestingModule() == expectedTeardownValue) {
        testBed.resetTestingModule();
        resetFakeAsyncZone();
      }
    };

/// Configures the test module with [moduleDef], then runs [fn] (Angular's
/// `withModule`).
FutureOr<void> Function() withModule(TestModuleMetadata moduleDef, FutureOr<void> Function() fn) => () {
      TestBedImpl.instance.configureTestingModule(moduleDef);
      return fn();
    };

const Object _absent = _Absent();

class _Absent {
  const _Absent();
}

int _nextRootElementId = 0;

/// Implementation of [TestBed] (Angular's `TestBedImpl`).
class TestBedImpl {
  TestBedImpl._();

  static TestBedImpl? _instance;

  /// The shared instance.
  static TestBedImpl get instance => _instance ??= TestBedImpl._();

  static ModuleTeardownOptions? _environmentTeardownOptions;
  static bool? _environmentErrorOnUnknownElementsOption;
  static bool? _environmentErrorOnUnknownPropertiesOption;

  TestPlatform? _platform;
  bool _environmentInitialized = false;

  // Test module configuration.
  final List<Object> _providers = [];
  final List<Object> _imports = [];
  final Map<Object, Provider> _providerOverrides = {};
  ModuleTeardownOptions? _instanceTeardownOptions;
  bool? _instanceErrorOnUnknownElementsOption;
  bool? _instanceErrorOnUnknownPropertiesOption;
  bool? _instanceInferTagName;
  DeferBlockBehavior _instanceDeferBlockBehavior = deferBlockDefaultBehavior;
  bool _instanceAnimationsEnabled = animationsEnabledDefault;
  bool _rethrowApplicationErrors = rethrowApplicationErrorsDefault;

  // The instantiated test module.
  ApplicationRef? _testAppRef;
  TestComponentRenderer? _testRenderer;
  Future<void>? _initializing;
  List<AbstractFixture<Object?>> _activeFixtures = [];

  /// The test platform (the default one unless [initTestEnvironment] was
  /// called).
  TestPlatform get platform => _platform ??= defaultTestPlatform();

  /// See [TestBed.initTestEnvironment].
  void initTestEnvironment(TestPlatform platform, [TestEnvironmentOptions? options]) {
    if (_environmentInitialized) {
      throw StateError('Cannot set base providers because it has already been called');
    }
    _environmentInitialized = true;
    _platform = platform;
    _environmentTeardownOptions = options?.teardown;
    _environmentErrorOnUnknownElementsOption = options?.errorOnUnknownElements;
    _environmentErrorOnUnknownPropertiesOption = options?.errorOnUnknownProperties;
  }

  /// See [TestBed.resetTestEnvironment].
  void resetTestEnvironment() {
    resetTestingModule();
    _platform = null;
    _environmentInitialized = false;
    _environmentTeardownOptions = null;
    _environmentErrorOnUnknownElementsOption = null;
    _environmentErrorOnUnknownPropertiesOption = null;
  }

  /// See [TestBed.resetTestingModule].
  TestBedImpl resetTestingModule() {
    try {
      _destroyActiveFixtures();
    } finally {
      try {
        if (shouldTearDownTestingModule()) _tearDownTestingModule();
      } finally {
        _testAppRef = null;
        _testRenderer = null;
        _initializing = null;
        // The last renderer stays the active one: tests may inspect the
        // nodes of destroyed fixtures.
        debugProviderOverrides = null;
        debugDefinitionOverrides = null;
        resetReplacedMetadata();
        _providers.clear();
        _imports.clear();
        _providerOverrides.clear();
        _instanceTeardownOptions = null;
        _instanceErrorOnUnknownElementsOption = null;
        _instanceErrorOnUnknownPropertiesOption = null;
        _instanceInferTagName = null;
        _instanceDeferBlockBehavior = deferBlockDefaultBehavior;
        _instanceAnimationsEnabled = animationsEnabledDefault;
        _rethrowApplicationErrors = rethrowApplicationErrorsDefault;
      }
    }
    return this;
  }

  /// See [TestBed.configureTestingModule].
  TestBedImpl configureTestingModule(TestModuleMetadata moduleDef) {
    _assertNotInstantiated('TestBed.configureTestingModule', 'configure the test module');
    // The options are re-assigned even when absent, so they never carry
    // over between tests.
    _instanceTeardownOptions = moduleDef.teardown;
    _instanceErrorOnUnknownElementsOption = moduleDef.errorOnUnknownElements;
    _instanceErrorOnUnknownPropertiesOption = moduleDef.errorOnUnknownProperties;
    _instanceInferTagName = moduleDef.inferTagName;
    _instanceDeferBlockBehavior = moduleDef.deferBlockBehavior ?? deferBlockDefaultBehavior;
    _instanceAnimationsEnabled = moduleDef.animationsEnabled ?? animationsEnabledDefault;
    _rethrowApplicationErrors = moduleDef.rethrowApplicationErrors ?? rethrowApplicationErrorsDefault;
    _imports.addAll(moduleDef.imports);
    _providers.addAll(moduleDef.providers);
    return this;
  }

  /// See [TestBed.compileComponents].
  Future<void> compileComponents() => _initializing ?? Future<void>.value();

  /// See [TestBed.overrideProvider].
  TestBedImpl overrideProvider(Object token,
      {Object? useValue = _absent, Object? Function()? useFactory, bool multi = false}) {
    _assertNotInstantiated('overrideProvider', 'override provider');
    final hasValue = !identical(useValue, _absent);
    if (hasValue == (useFactory != null)) {
      throw ArgumentError('overrideProvider($token) needs exactly one of useValue and useFactory.');
    }
    // A multi override replaces the whole list of multi providers, so it is
    // registered as a single provider of the list ([multi] documents the
    // intent, as in Angular).
    _providerOverrides[token] = hasValue ? ValueProvider(token, useValue) : FactoryProvider(token, useFactory!);
    return this;
  }

  /// See [TestBed.overrideComponent].
  TestBedImpl overrideComponent(ComponentDef<Object?> component, ComponentDef<Object?> replacement) {
    _assertNotInstantiated('overrideComponent', 'override component metadata');
    return _overrideDef(component, replacement, component.canBeReplacedBy(replacement), component.type, replacement.type);
  }

  /// See [TestBed.overrideDirective].
  TestBedImpl overrideDirective(DirectiveDef<Object?> directive, DirectiveDef<Object?> replacement) {
    _assertNotInstantiated('overrideDirective', 'override directive metadata');
    if (replacement.providers != null) {
      // TODO(testing): the provider tables of the templates merge the
      // providers of the directives of an element.
      throw ArgumentError('The providers of ${replacement.type} cannot replace those of ${directive.type}: remove them '
          'and use TestBed.overrideProvider.');
    }
    return _overrideDef(directive, replacement, directive.canBeReplacedBy(replacement), directive.type, replacement.type);
  }

  /// See [TestBed.overridePipe].
  TestBedImpl overridePipe(PipeDef<Object?> pipe, PipeDef<Object?> replacement) {
    _assertNotInstantiated('overridePipe', 'override pipe metadata');
    if (pipe.pure != replacement.pure) {
      throw ArgumentError('The pipes ${pipe.type} and ${replacement.type} must be both pure, or both impure.');
    }
    return _overrideDef(pipe, replacement, pipe.canBeReplacedBy(replacement), pipe.type, replacement.type);
  }

  TestBedImpl _overrideDef(Object def, Object replacement, bool compatible, Type type, Type replacementType) {
    if (!compatible) {
      throw ArgumentError('$replacementType cannot replace $type: it must extend or implement it.');
    }
    (debugDefinitionOverrides ??= Map.identity())[def] = replacement;
    return this;
  }

  /// See [TestBed.inject].
  T inject<T>(Object token, {bool optional = false, bool self = false, bool skipSelf = false}) {
    if (token == TestBed || token == TestBedImpl) return this as T;
    return _testModule.injector.get<T>(token, optional: optional, self: self, skipSelf: skipSelf);
  }

  /// See [TestBed.runInInjectionContext].
  R runInInjectionContext<R>(R Function() fn) => _testModule.injector.runInContext(fn);

  /// See [TestBed.execute].
  Object? execute(List<Object> tokens, Function fn) => Function.apply(fn, [for (final t in tokens) inject<Object?>(t)]);

  /// See [TestBed.createComponent].
  ComponentFixture<C> createComponent<C>(ComponentDef<C> component,
      {bool? inferTagName, List<Binding> bindings = const []}) {
    final shouldInferTagName = inferTagName ?? _instanceInferTagName ?? false;
    return _createFixture(component, shouldInferTagName ? inferTagNameFromDefinition(component) : null,
        bindings: bindings, createFixture: ComponentFixture<C>.new);
  }

  /// See [TestBed.createDirective].
  DirectiveFixture<D> createDirective<D>(DirectiveDef<D> directive,
      {String? tagName, List<Binding> bindings = const []}) {
    tagName ??= _tagNameOfSelector(directive);
    return _createFixture<Object?, DirectiveFixture<D>>(_directiveTestHostDef, tagName,
        directives: [DirectiveWithBindings(directive, bindings)],
        createFixture: (ref) => DirectiveFixture<D>(ref, ref.injector.get<D>(directive.type, self: true)));
  }

  static final RegExp _elementName = RegExp(r'^[a-zA-Z][\w-]*');

  static String _tagNameOfSelector(DirectiveDef<Object?> directive) {
    final names = {
      for (final selector in directive.selector.split(','))
        if (_elementName.stringMatch(selector.trim()) case final name?) name,
    };
    if (names.length == 1) return names.single;
    if (names.isEmpty) {
      throw StateError('Cannot determine tag name for ${directive.type}, because one was not set in the options and '
          'the selector for ${directive.type} does not include a tag name. Specify which tag name should be used '
          'via the `tagName` option.');
    }
    throw StateError('Directive ${directive.type} specifies multiple tag names in its selector (${names.join(', ')}). '
        'Specify which tag name should be used via the `tagName` option.');
  }

  F _createFixture<C, F extends AbstractFixture<C>>(ComponentDef<C> component, String? tagName,
      {List<Object> directives = const [],
      List<Binding> bindings = const [],
      required F Function(ComponentRef<C> ref) createFixture}) {
    final app = _testModule;
    final renderer = _testRenderer!;
    final host = renderer.insertRootElement('root${_nextRootElementId++}', tagName);
    F initComponent() {
      final ref = createDynamicComponent(
        component,
        // The one of the test module, which may wrap the platform's
        // (`provideAnimations()`).
        renderer: app.renderer,
        hostElement: host,
        // As a root component: element-only lookups stop at the root, then
        // the test application's environment injector.
        parentInjector: ChainedInjector(Injector.nullInjector, app.injector),
        errorHandler: app.errorHandler,
        scheduler: app.scheduler,
        directives: directives,
        bindings: bindings,
      );
      return runInInjectionContext(() => createFixture(ref));
    }

    // Created in the application's zone (a no-op zone when zoneless), unless
    // ComponentFixtureNoNgZone is set.
    final noNgZone = app.injector.get<bool?>(ComponentFixtureNoNgZone, optional: true) ?? false;
    final fixture = noNgZone ? initComponent() : app.injector.get<NgZone>(NgZone).run(initComponent);
    _activeFixtures.add(fixture);
    return fixture;
  }

  /// See [TestBed.getLastFixture].
  ComponentFixture<C> getLastFixture<C>() {
    for (var i = _activeFixtures.length - 1; i >= 0; i--) {
      final fixture = _activeFixtures[i];
      if (fixture is ComponentFixture<C>) return fixture;
    }
    throw StateError('No fixture has been created yet.');
  }

  /// See [TestBed.tick].
  void tick() {
    final appRef = inject<ApplicationRef>(ApplicationRef);
    try {
      appRef.includeAllTestViews = true;
      appRef.tick();
    } finally {
      appRef.includeAllTestViews = false;
    }
  }

  /// Whether errors thrown while tearing down are rethrown.
  bool shouldRethrowTeardownErrors() {
    final instanceOptions = _instanceTeardownOptions;
    final environmentOptions = _environmentTeardownOptions;
    // Without teardown options, keep the default behavior.
    if (instanceOptions == null && environmentOptions == null) return teardownTestingModuleOnDestroyDefault;
    return instanceOptions?.rethrowErrors ?? environmentOptions?.rethrowErrors ?? shouldTearDownTestingModule();
  }

  /// See [TestModuleMetadata.errorOnUnknownElements].
  bool shouldThrowErrorOnUnknownElements() =>
      _instanceErrorOnUnknownElementsOption ??
      _environmentErrorOnUnknownElementsOption ??
      throwOnUnknownElementsDefault;

  /// See [TestModuleMetadata.errorOnUnknownProperties].
  bool shouldThrowErrorOnUnknownProperties() =>
      _instanceErrorOnUnknownPropertiesOption ??
      _environmentErrorOnUnknownPropertiesOption ??
      throwOnUnknownPropertiesDefault;

  /// Whether the test module is destroyed after each test.
  bool shouldTearDownTestingModule() =>
      _instanceTeardownOptions?.destroyAfterEach ??
      _environmentTeardownOptions?.destroyAfterEach ??
      teardownTestingModuleOnDestroyDefault;

  /// The configured behavior of `@defer` blocks.
  DeferBlockBehavior getDeferBlockBehavior() => _instanceDeferBlockBehavior;

  /// Whether the test module has been instantiated.
  bool get isTestModuleInstantiated => _testAppRef != null;

  ApplicationRef get _testModule => _testAppRef ??= _createTestModule();

  ApplicationRef _createTestModule() {
    final platform = this.platform;
    final renderer = platform.createRenderer();
    activeTestRenderer = renderer;
    final rethrowErrors = _rethrowApplicationErrors;
    final overrides = Map<Object, Provider>.of(_providerOverrides);
    debugProviderOverrides = overrides.isEmpty ? null : overrides;
    final app = createApplicationRefSync(
      // The name of the testing module of Angular.
      injectorName: 'DynamicTestModule',
      initializeInZone: false,
      renderer: renderer,
      platformId: platform.platformId,
      document: renderer.document,
      frameScheduler: platform.frameScheduler,
      platformProviders: platform.platformProviders(renderer),
      providers: [
        ...platform.providers(renderer),
        // As Angular's testing modules, unlike the AngularDart test beds, which
        // use the same platforms with the history of the browser.
        ...provideFakePlatformNavigation(),
        ValueProvider(TestComponentRenderer, renderer),
        ValueProvider(DEFER_BLOCK_CONFIG, DeferBlockConfig(behavior: _instanceDeferBlockBehavior)),
        ValueProvider(ANIMATIONS_DISABLED, !_instanceAnimationsEnabled),
        FactoryProvider(TestBedApplicationErrorHandler,
            () => TestBedApplicationErrorHandler(di.inject<EnvironmentInjector>(EnvironmentInjector))),
        FactoryProvider(INTERNAL_APPLICATION_ERROR_HANDLER, () {
          if (rethrowErrors) {
            final handler = di.inject<TestBedApplicationErrorHandler>(TestBedApplicationErrorHandler);
            return handler.handleError;
          }
          final injector = di.inject<EnvironmentInjector>(EnvironmentInjector);
          return (Object e, StackTrace? st) =>
              (injector.get<ErrorHandler?>(ErrorHandler, optional: true) ?? const ErrorHandler()).handleError(e, st);
        }),
        ..._imports,
        ..._providers,
        ...overrides.values,
      ],
    );
    _testRenderer = renderer;
    final initStatus = app.injector.get<ApplicationInitStatus>(ApplicationInitStatus)..runInitializers();
    if (!initStatus.done) _initializing = initStatus.donePromise;
    return app;
  }

  void _assertNotInstantiated(String methodName, String methodDescription) {
    if (_testAppRef != null) {
      throw StateError('Cannot $methodDescription when the test module has already been instantiated. '
          'Make sure you are not using `inject` before `$methodName`.');
    }
  }

  void _destroyActiveFixtures() {
    var errorCount = 0;
    for (final fixture in _activeFixtures) {
      try {
        fixture.destroy();
      } catch (e, st) {
        errorCount++;
        // ignore: avoid_print
        print('Error during cleanup of component ${fixture is DirectiveFixture<Object?> ? fixture.directiveInstance : fixture.hostRef.instance}: $e\n$st');
      }
    }
    _activeFixtures = [];
    if (errorCount > 0 && shouldRethrowTeardownErrors()) {
      throw StateError('$errorCount ${errorCount == 1 ? 'fixture' : 'fixtures'} threw errors during cleanup');
    }
  }

  void _tearDownTestingModule() {
    final app = _testAppRef;
    if (app == null) return;
    final renderer = _testRenderer!;
    try {
      app.destroy();
    } catch (e, st) {
      if (shouldRethrowTeardownErrors()) rethrow;
      // ignore: avoid_print
      print('Error during cleanup of a testing module: $e\n$st');
    } finally {
      // The component styles are removed by the application's
      // SharedStylesHost, destroyed with it (as in Angular).
      renderer.removeAllRootElements();
    }
  }
}

/// The tag name of the host element of [def] when `inferTagName` is set:
/// the element of its first selector, `div` when it has none (Angular's
/// `inferTagNameFromDefinition`).
String inferTagNameFromDefinition(ComponentDef<Object?> def) {
  final selectors = CssSelector.parse(def.selector, angularDart: true);
  final element = selectors.isEmpty ? null : selectors.first.element;
  return (element == null || element.isEmpty || element == '*' ? 'div' : element).toLowerCase();
}

/// The component hosting the directive of a [DirectiveFixture].
class _DirectiveTestHost {}

final ComponentDef<Object?> _directiveTestHostDef = ComponentDef<Object?>(
  type: _DirectiveTestHost,
  selector: 'ng-directive-test-host',
  factory: _DirectiveTestHost.new,
  template: _DirectiveTestHostView.new,
);

final class _DirectiveTestHostView extends ComponentView<Object?> {
  _DirectiveTestHostView(super.ref);

  @override
  void createView() {}

  @override
  void updateView() {}
}
