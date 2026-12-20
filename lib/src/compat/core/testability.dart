// AngularDart `Testability` (ngdart 8.0.0-dev.4 lib/src/testability/): tells
// end-to-end test tools when an application is stable.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
library;

import 'dart:async';

import 'di.dart';
import 'testability_unsupported.dart' if (dart.library.js_interop) 'testability_window.dart';
import 'zone.dart';

/// The [Testability] providers, to add to the application's root injector:
///
/// ```dart
/// @GenerateInjector([testabilityProvider])
/// final InjectorFactory appInjector = ng.appInjector$Injector;
/// ```
const List<Provider> testabilityProvider = [
  FactoryProvider(Testability, createTestability, deps: [NgZone]),
  FactoryProvider(TestabilityRegistry, createTestabilityRegistry),
];

/// Not public: the factories of [testabilityProvider].
Testability createTestability(NgZone zone) => Testability(zone);
TestabilityRegistry createTestabilityRegistry() => TestabilityRegistry();

/// Tells whether an application is stable: its zone runs no code and has no
/// pending timer, so that its DOM is not expected to change.
///
/// `runApp` registers the one of the application's injector, which makes it
/// available to JavaScript (see [TestabilityRegistry]).
class Testability {
  Testability(this._ngZone);

  final NgZone _ngZone;
  List<void Function()>? _callWhenStable;

  /// Whether the application is stable.
  bool get isStable => !_ngZone.isRunning && !_ngZone.hasPendingMacrotasks;

  /// Calls [callback] when the application is stable, never synchronously.
  void whenStable(void Function() callback) {
    final pending = _callWhenStable;
    if (pending != null) {
      pending.add(callback);
    } else {
      _callWhenStable = [callback];
      _ngZone.runOutsideAngular(() {
        // At the end of the event loop turn.
        _ngZone.onTurnDone.listen((_) => scheduleMicrotask(_runCallbacksIfStable));
      });
    }
    _runCallbacksIfStable();
  }

  void _runCallbacksIfStable() {
    // When not stable, this is called again.
    if (isStable) scheduleMicrotask(_runCallbacks);
  }

  void _runCallbacks() {
    final pending = _callWhenStable!;
    while (pending.isNotEmpty) {
      pending.removeLast()();
    }
  }
}

/// The [Testability] of the applications, by root element. In a browser, it
/// is available to JavaScript: `getAngularTestability(element)`,
/// `getAllAngularTestabilities()` and `frameworkStabilizers` of `window`.
class TestabilityRegistry {
  TestabilityRegistry() {
    addToWindow(this);
  }

  final Map<Object, Testability> _appRoots = {};

  /// Associates the root element [appRoot] with [testability].
  void registerApplication(Object appRoot, Testability testability) => _appRoots[appRoot] = testability;

  /// The testability registered for [appRoot], or null.
  Testability? testabilityFor(Object appRoot) => _appRoots[appRoot];

  /// Every registered testability.
  Iterable<Testability> get allTestabilities => _appRoots.values;
}

/// Registers the [Testability] that [injector] provides, if any, for the root
/// element [location] (ngdart's `ApplicationRef.bootstrap`).
void registerTestability(Injector injector, Object location) {
  final testability = injector.provideTypeOptional<Testability>(Testability);
  if (testability == null) return;
  injector.provideType<TestabilityRegistry>(TestabilityRegistry).registerApplication(location, testability);
}
