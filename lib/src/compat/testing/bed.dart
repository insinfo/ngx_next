// Ported from ngtest 5.0.0-dev.3 `lib/src/frontend/bed.dart`.
// Copyright 2016, the Dart project authors. BSD license: see the LICENSE file
// in this directory.
//
// The test application is an AngularDart application on the test platform of
// ngx_next's TestBed (see bootstrap.dart): `dart test` renders into the
// server DOM in the VM, `dart test -p chrome` into the page.
library;

import 'dart:async';

import '../../core/application_ref.dart' show ApplicationRef;
import '../core/di.dart' show Injector, InjectorFactory, generatedInjector;
import '../core/linker.dart' show ComponentFactory;
import '../core/zone.dart' show NgZone;
import 'bootstrap.dart';
import 'errors.dart';
import 'fixture.dart';
import 'ng_zone/real_time_stabilizer.dart';
import 'ng_zone/timer_hook_zone.dart';
import 'stabilizer.dart';

/// Used to determine if there is an actively executing test.
NgTestFixture<void>? activeTest;

/// If any [NgTestFixture] is currently executing, calls `dispose` on it.
///
/// Returns a future that completes when the test is destroyed.
///
/// This function is meant to be used within
/// the `tearDown` function of `package:test`:
/// ```dart
/// tearDown(() => disposeAnyRunningTest());
/// ```
Future<void> disposeAnyRunningTest() async {
  return activeTest?.dispose();
}

/// An immutable builder for creating a pre-configured AngularDart application.
///
/// The root component type [T] that is created is essentially the same as a
/// root application component you would create normally with `bootstrap`.
///
/// For a simple test:
/// ```dart
/// group('$HelloWorldComponent', () {
///   tearDown(() => disposeAnyRunningTest());
///
///   test('should render "Hello World"', () async {
///     var bed = new NgTestBed<HelloWorldComponent>();
///     var fixture = await bed.create();
///     expect(fixture.text, contains('Hello World'));
///   });
/// });
/// ```
///
/// New behavior and features can be added in a hierarchy of tests:
/// ```dart
/// group('My tests', () {
///   NgTestBed<HelloWorldComponent> bed;
///   NgTestFixture<HelloWorldComponent> fixture;
///
///   setUp(() => bed = new NgTestBed<HelloWorldComponent>());
///   tearDown(() => disposeAnyRunningTest());
///
///   test('should render "Hello World", () async {
///     fixture = await bed.create();
///     expect(fixture.text, contains('Hello World'));
///   });
///
///   test('should render "Hello World" in all-caps', () async {
///     bed = bed.addProviders(const [
///       const Provider(TextFormatter, useClass: AllCapsTextFormatter),
///     ]);
///     fixture = await bed.create();
///     expect(fixture.text, contains('HELLO WORLD'));
///   });
/// });
/// ```
class NgTestBed<T extends Object> {
  static Injector _defaultRootInjector(Injector parent) => parent;

  static NgTestStabilizer _alwaysStable(
    Injector _,
  ) =>
      NgTestStabilizer.alwaysStable;

  static NgTestStabilizer _defaultStabilizers(
    Injector injector, [
    TimerHookZone? timerZone,
  ]) {
    // There is no good way in Dart to support a union between two function
    // types with different amounts of required, positional arguments, without
    // taking `Object` or `Function` and casting.
    //
    // NgTestStabilizer Function(Injector) &
    // NgTestStabilizer Function(Injector, [Object?])
    // ... *are* compatible though, so we rely on that for this internal code.
    //
    // (We assume if _defaultStabilizers is invoked, timerZone has been set.)
    return RealTimeNgZoneStabilizer(timerZone!, injector.provideType<NgZone>(NgZone));
  }

  final Object? _host;
  final NgTestStabilizerFactory _createStabilizer;

  // TODO(b/157257828): Split initReflector APIs into a separate class.
  final ComponentFactory<T> _componentFactory;
  final InjectorFactory _rootInjector;

  /// Create a new [NgTestBed] that uses the provided [component] factory.
  ///
  /// The component is created in [host], an element of the test platform's
  /// document (in browsers, an element of the page), or by default in a new
  /// `<ng-test-bed>` element appended to the document's body.
  ///
  /// [rootInjector] creates the injector of the test application's services,
  /// usually from a generated `@GenerateInjector` factory; [addInjector] and
  /// [addProviders] wrap it with more services.
  ///
  /// ```dart
  /// void main() {
  ///   final ngTestBed = NgTestBed(
  ///     SomeComponentNgFactory,
  ///     rootInjector: ([parent]) => new Injector.map({
  ///       Service: new Service(),
  ///     }, parent),
  ///   );
  /// }
  /// ```
  factory NgTestBed(
    ComponentFactory<T> component, {
    Object? host,
    InjectorFactory rootInjector = _defaultRootInjector,
    bool watchAngularLifecycle = true,
  }) {
    // ngtest throws GenericTypeMissingError when T is `dynamic`, which the
    // `Object` bound of T now excludes.
    return NgTestBed<T>._useComponentFactory(
      component: component,
      rootInjector: rootInjector,
      host: host,
      watchAngularLifecycle: watchAngularLifecycle,
    );
  }

  /// The `NgTestBed.forComponent` constructor of earlier versions of
  /// `package:angular_test`: same as [NgTestBed.new].
  factory NgTestBed.forComponent(
    ComponentFactory<T> component, {
    Object? host,
    InjectorFactory rootInjector = _defaultRootInjector,
    bool watchAngularLifecycle = true,
  }) =>
      NgTestBed<T>(component, host: host, rootInjector: rootInjector, watchAngularLifecycle: watchAngularLifecycle);

  NgTestBed._({
    Object? host,
    required NgTestStabilizerFactory stabilizer,
    InjectorFactory? rootInjector,
    required ComponentFactory<T> component,
  })  : _host = host,
        _createStabilizer = stabilizer,
        _rootInjector = rootInjector ?? _defaultRootInjector,
        _componentFactory = component;

  NgTestBed._useComponentFactory({
    Object? host,
    required ComponentFactory<T> component,
    required InjectorFactory rootInjector,
    required bool watchAngularLifecycle,
  })  : _host = host,
        _createStabilizer =
            watchAngularLifecycle ? _defaultStabilizers : _alwaysStable,
        _rootInjector = rootInjector,
        _componentFactory = component;

  /// Returns a new instance of [NgTestBed] with the root injector wrapped.
  ///
  /// That is, [factory] will _supplement_ the existing injector(s). In most
  /// cases this is likely not required unless you are re-using test
  /// configuration across many tests with subtle differences.
  NgTestBed<T> addInjector(InjectorFactory factory) {
    return fork(
      rootInjector: (Injector parent) => _rootInjector(factory(parent)),
    );
  }

  /// Returns a new instance of [NgTestBed] whose root injector also provides
  /// [providers] (AngularDart providers, as in `@GenerateInjector`).
  ///
  /// ngtest 5 only has [addInjector]; this is the `addProviders` of earlier
  /// versions of `package:angular_test`, without reflection: like the
  /// providers of `@Component` and `@GenerateInjector`, a provider naming a
  /// class (`ClassProvider(Foo)`, `Foo`) or a function with parameters
  /// (`FactoryProvider(Foo, createFoo)`) needs the factory the ngx compiler
  /// generates for it, i.e. the class or function must also appear in the
  /// providers of a compiled annotation (`ValueProvider`s, `ExistingProvider`s
  /// and parameterless factory functions do not).
  NgTestBed<T> addProviders(Iterable<Object> providers) {
    final list = List<Object>.of(providers);
    return addInjector((parent) => generatedInjector(list, parent));
  }

  /// Returns a new instance of [NgTestBed] with [stabilizers] added.
  NgTestBed<T> addStabilizers(Iterable<NgTestStabilizerFactory> stabilizers) {
    // [_alwaysStable] is the default stabilizer when there is no other
    // stabilizers. It should be removed when other stabilizers exist.
    if (_createStabilizer == _alwaysStable) {
      return fork(stabilizer: composeStabilizers(stabilizers));
    }
    return fork(
      stabilizer: composeStabilizers([_createStabilizer, ...stabilizers]),
    );
  }

  /// Creates a new test application with [T] as the root component.
  ///
  /// If [beforeChangeDetection] is set, it is called _before_ any initial
  /// change detection (so you can do initialization of component state that
  /// might be required).
  ///
  /// Returns a future that completes with a fixture around the component.
  Future<NgTestFixture<T>> create({
    FutureOr<void> Function(Injector)? beforeComponentCreated,
    FutureOr<void> Function(T instance)? beforeChangeDetection,
  }) {
    // We *purposefully* do not use async/await here - that always adds an
    // additional micro-task - we want this to fail fast without entering an
    // asynchronous event if another test is running.
    _checkForActiveTest();

    // Future.sync promotes synchronous errors to Future.error if they occur.
    return Future<NgTestFixture<T>>.sync(() {
      // Ensure that no tests have started since the last microtask.
      _checkForActiveTest();

      // Create a zone to intercept timer creation.
      final timerHookZone = TimerHookZone();
      late final NgZone ngZoneInstance;
      NgZone ngZoneFactory() {
        return timerHookZone.run(() {
          return ngZoneInstance = NgZone();
        });
      }

      // Created within "createStabilizersAndRunUserHook".
      late final NgTestStabilizer allStabilizers;

      Future<void> createStabilizersAndRunUserHook(Injector injector) async {
        // Some internal stabilizers get access to the TimerHookZone.
        // Most (i.e. user-land) stabilizers do not.
        final createStabilizer = _createStabilizer;
        allStabilizers = createStabilizer is AllowTimerHookZoneAccess
            ? createStabilizer(injector, timerHookZone)
            : createStabilizer(injector);

        // If there is no user hook, we are done.
        if (beforeComponentCreated == null) {
          return;
        }

        // If there is a user hook, execute it within the ngZone:
        final completer = Completer<void>();
        ngZoneInstance.runGuarded(() async {
          try {
            await beforeComponentCreated(injector);
            completer.complete();
          } catch (e, s) {
            completer.completeError(e, s);
          }
        });
        return completer.future.whenComplete(() => allStabilizers.update());
      }

      return bootstrapForTest<T>(
        _componentFactory,
        // null: a new `<ng-test-bed>` element appended to the document's body.
        _host,
        _rootInjector,
        beforeComponentCreated: createStabilizersAndRunUserHook,
        beforeChangeDetection: beforeChangeDetection,
        createNgZone: ngZoneFactory,
      ).then((componentRef) async {
        _checkForActiveTest();
        await allStabilizers.stabilize();
        final testFixture = NgTestFixture<T>(
          componentRef.injector.provideType<ApplicationRef>(ApplicationRef),
          componentRef,
          allStabilizers,
        );
        // We need the local variable to capture the generic type T.
        activeTest = testFixture;
        return testFixture;
      });
    });
  }

  static void _checkForActiveTest() {
    if (activeTest != null) {
      throw TestAlreadyRunningError();
    }
  }

  /// Creates a new instance of [NgTestBed].
  ///
  /// Any non-null value overrides the existing properties.
  NgTestBed<E> fork<E extends T>({
    Object? host,
    ComponentFactory<E>? component,
    InjectorFactory? rootInjector,
    NgTestStabilizerFactory? stabilizer,
  }) {
    return NgTestBed<E>._(
      host: host ?? _host,
      stabilizer: stabilizer ?? _createStabilizer,
      rootInjector: rootInjector ?? _rootInjector,
      component: component ?? _componentFactory as ComponentFactory<E>,
    );
  }

  /// Returns a new instance of [NgTestBed] with [component] overrode.
  NgTestBed<E> setComponent<E extends T>(ComponentFactory<E> component) {
    return fork<E>(component: component);
  }

  /// Returns a new instance of [NgTestBed] with [host] overrode.
  NgTestBed<T> setHost(Object host) => fork(host: host);
}
