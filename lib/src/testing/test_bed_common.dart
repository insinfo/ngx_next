// Port of angular/packages/core/testing/src/test_bed_common.ts and
// application_error_handler.ts.
import '../core/defer/defer.dart' show DeferBlockBehavior;
import '../core/di/injector.dart';
import '../core/view/view.dart' show ErrorHandler;

/// Whether the test module is destroyed after each test by default
/// (Angular's `TEARDOWN_TESTING_MODULE_ON_DESTROY_DEFAULT`).
const bool teardownTestingModuleOnDestroyDefault = true;

/// Default of `errorOnUnknownElements` (Angular's
/// `THROW_ON_UNKNOWN_ELEMENTS_DEFAULT`).
const bool throwOnUnknownElementsDefault = false;

/// Default of `errorOnUnknownProperties` (Angular's
/// `THROW_ON_UNKNOWN_PROPERTIES_DEFAULT`).
const bool throwOnUnknownPropertiesDefault = false;

/// Default behavior of `@defer` blocks in tests (Angular's
/// `DEFER_BLOCK_DEFAULT_BEHAVIOR`).
const DeferBlockBehavior deferBlockDefaultBehavior = DeferBlockBehavior.playthrough;

/// Whether `animate.enter` and `animate.leave` run in tests by default
/// (Angular's `ANIMATIONS_ENABLED_DEFAULT`).
const bool animationsEnabledDefault = false;

/// Whether errors of the application are rethrown by default (Angular's
/// `RETHROW_APPLICATION_ERRORS_DEFAULT`).
const bool rethrowApplicationErrorsDefault = true;

/// Whether fixtures check their component automatically, as applications
/// do (Angular's `ComponentFixtureAutoDetect`). Defaults to true with
/// zoneless change detection (the default) and to false with
/// `provideZoneChangeDetection()`.
// ignore: constant_identifier_names
const InjectionToken<bool> ComponentFixtureAutoDetect = InjectionToken<bool>('ComponentFixtureAutoDetect');

/// When true, `TestBed.createComponent` does not create the component in
/// the application's `NgZone` and `ComponentFixture.ngZone` is null
/// (Angular's `ComponentFixtureNoNgZone`).
// ignore: constant_identifier_names
const InjectionToken<bool> ComponentFixtureNoNgZone = InjectionToken<bool>('ComponentFixtureNoNgZone');

/// How the test module is torn down (Angular's `ModuleTeardownOptions`).
class ModuleTeardownOptions {
  const ModuleTeardownOptions({required this.destroyAfterEach, this.rethrowErrors});

  /// Whether the test module is destroyed after each test.
  final bool destroyAfterEach;

  /// Whether errors thrown during teardown are rethrown. Defaults to
  /// [destroyAfterEach].
  final bool? rethrowErrors;
}

/// Options of `TestBed.initTestEnvironment` (Angular's
/// `TestEnvironmentOptions`).
class TestEnvironmentOptions {
  const TestEnvironmentOptions({this.teardown, this.errorOnUnknownElements, this.errorOnUnknownProperties});

  final ModuleTeardownOptions? teardown;

  /// See [TestModuleMetadata.errorOnUnknownElements].
  final bool? errorOnUnknownElements;

  /// See [TestModuleMetadata.errorOnUnknownProperties].
  final bool? errorOnUnknownProperties;
}

/// Configuration of the test module (Angular's `TestModuleMetadata`).
class TestModuleMetadata {
  const TestModuleMetadata({
    this.providers = const [],
    this.imports = const [],
    this.teardown,
    this.errorOnUnknownElements,
    this.errorOnUnknownProperties,
    this.rethrowApplicationErrors,
    this.deferBlockBehavior,
    this.inferTagName,
    this.animationsEnabled,
  });

  /// Providers of the test application's environment injector.
  final List<Object> providers;

  /// Provider bundles ([EnvironmentProviders], provider lists) to import.
  /// ngx has no NgModules: standalone components resolve their imports at
  /// compile time, so only providers are imported.
  final List<Object> imports;

  final ModuleTeardownOptions? teardown;

  /// Accepted for compatibility: ngx reports unknown elements in templates
  /// at compile time (NG8001), so the option has no runtime effect.
  final bool? errorOnUnknownElements;

  /// Accepted for compatibility: ngx reports unknown properties in templates
  /// at compile time (NG8002), so the option has no runtime effect.
  final bool? errorOnUnknownProperties;

  /// Whether errors of change detection and listeners are rethrown (and
  /// reject pending `whenStable()` futures) instead of only being reported
  /// to the [ErrorHandler]. Defaults to true.
  final bool? rethrowApplicationErrors;

  /// How `@defer` blocks behave. Defaults to
  /// [DeferBlockBehavior.playthrough].
  final DeferBlockBehavior? deferBlockBehavior;

  /// Whether `animate.enter` and `animate.leave` run as usual. By default
  /// ([animationsEnabledDefault]) they are disabled.
  final bool? animationsEnabled;

  /// Whether the host element of created components is named after their
  /// selector instead of `div`.
  final bool? inferTagName;
}

/// Reports application errors to the user's [ErrorHandler], then rethrows
/// them, or rejects the pending `whenStable()` futures of fixtures (Angular's
/// `TestBedApplicationErrorHandler`).
class TestBedApplicationErrorHandler {
  TestBedApplicationErrorHandler(this._injector);

  final EnvironmentInjector _injector;
  ErrorHandler? _userErrorHandler;

  /// Rejects the pending `whenStable()` futures of fixtures.
  final Set<void Function(Object error, StackTrace stackTrace)> whenStableRejectFunctions = {};

  void handleError(Object error, [StackTrace? stackTrace]) {
    var e = error;
    var st = stackTrace ?? StackTrace.current;
    try {
      final handler = _userErrorHandler ??=
          _injector.get<ErrorHandler?>(ErrorHandler, optional: true) ?? const ErrorHandler();
      handler.handleError(e, st);
    } catch (userError, userStackTrace) {
      e = userError;
      st = userStackTrace;
    }
    // Pending `whenStable()` futures fail with the error instead of
    // throwing it, so tests can expect the rejection.
    if (whenStableRejectFunctions.isNotEmpty) {
      final rejects = List<void Function(Object, StackTrace)>.of(whenStableRejectFunctions);
      whenStableRejectFunctions.clear();
      for (final reject in rejects) {
        reject(e, st);
      }
    } else {
      Error.throwWithStackTrace(e, st);
    }
  }
}
