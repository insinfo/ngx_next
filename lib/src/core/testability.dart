// Port of angular/packages/core/src/testability/testability.ts: tells test
// tools outside of the application (Protractor and others) when it is stable.
import 'dart:async';

import 'application_ref.dart' show APP_BOOTSTRAP_LISTENER;
import 'di/injector.dart';
import 'view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'view/view.dart' show ComponentRef;
import 'zone/ng_zone.dart';

/// Finds the [Testability] of an element, and publishes the registry to the
/// tools of the platform.
abstract interface class GetTestability {
  void addToWindow(TestabilityRegistry registry);
  Testability? findTestabilityInTree(TestabilityRegistry registry, Object? element, bool findInAncestors);
}

/// Provides the [GetTestability] of the platform.
// ignore: constant_identifier_names
const InjectionToken<GetTestability> TESTABILITY_GETTER = InjectionToken<GetTestability>('TESTABILITY_GETTER');

GetTestability? _testabilityGetter;

/// Sets the [GetTestability] of every registry.
void setTestabilityGetter(GetTestability? getter) => _testabilityGetter = getter;

class _WaitCallback {
  _WaitCallback(this.done);
  final void Function() done;
  Timer? timeout;
}

/// Reports whether an application is stable: no pending tasks, and no
/// microtasks and timers in its [NgZone].
///
/// Provided by `provideProtractorTestingSupport()` (`browser.dart`).
///
/// Angular ignores the pending tasks by default when Zone.js is loaded, which
/// sees the HTTP requests. A Dart zone does not, so they always count here.
/// There is no task-tracking zone either: no list of pending macrotasks and
/// no `updateCallback` of `whenStable`.
class Testability {
  Testability(this._ngZone, this._registry, GetTestability testabilityGetter)
      : _pendingTasks = inject<PendingTasksInternal>(PendingTasksInternal) {
    // The first application publishes the hooks.
    if (_testabilityGetter == null) {
      setTestabilityGetter(testabilityGetter);
      testabilityGetter.addToWindow(_registry);
    }
    final subscriptions = [
      _ngZone.onUnstable.listen((_) => _isZoneStable = false),
      _ngZone.runOutsideAngular(() => _ngZone.onStable.listen((_) => scheduleMicrotask(() {
            _isZoneStable = true;
            _runCallbacksIfReady();
          }))),
    ];
    inject<DestroyRef?>(DestroyRef, optional: true)?.onDestroy(() {
      for (final subscription in subscriptions) {
        subscription.cancel();
      }
    });
  }

  final NgZone _ngZone;
  final TestabilityRegistry _registry;
  final PendingTasksInternal _pendingTasks;
  bool _isZoneStable = true;
  bool _waitingForTasks = false;
  final List<_WaitCallback> _callbacks = [];

  /// Whether the application is stable.
  bool isStable() => _isZoneStable && !_ngZone.hasPendingMacrotasks && !_pendingTasks.hasPendingTasks;

  void _runCallbacksIfReady() {
    if (isStable()) {
      // Always asynchronous.
      scheduleMicrotask(() {
        while (_callbacks.isNotEmpty) {
          final callback = _callbacks.removeLast();
          callback.timeout?.cancel();
          callback.done();
        }
      });
    } else if (_pendingTasks.hasPendingTasks && !_waitingForTasks && _callbacks.isNotEmpty) {
      _waitingForTasks = true;
      _pendingTasks.whenStable().then((_) {
        _waitingForTasks = false;
        _runCallbacksIfReady();
      });
    }
  }

  /// Calls [doneCallback] when the application is stable, or after [timeout].
  void whenStable(void Function() doneCallback, [Duration? timeout]) {
    _ngZone.runOutsideAngular(() {
      final callback = _WaitCallback(doneCallback);
      if (timeout != null && timeout > Duration.zero) {
        callback.timeout = Timer(timeout, () {
          _callbacks.remove(callback);
          doneCallback();
        });
      }
      _callbacks.add(callback);
      _runCallbacksIfReady();
    });
  }

  /// Not implemented in Angular either.
  List<Object?> findProviders(Object? using, String provider, bool exactMatch) => const [];
}

/// The [Testability] of every application of the platform, by root element.
class TestabilityRegistry {
  final Map<Object, Testability> _applications = {};

  void registerApplication(Object token, Testability testability) => _applications[token] = testability;

  void unregisterApplication(Object token) => _applications.remove(token);

  void unregisterAllApplications() => _applications.clear();

  /// The testability of the application whose root element is [element].
  Testability? getTestability(Object? element) => _applications[element];

  List<Testability> getAllTestabilities() => _applications.values.toList();

  List<Object> getAllRootElements() => _applications.keys.toList();

  /// The testability of the application that [element] belongs to: of its
  /// root element, or with [findInAncestors], also of any element inside.
  Testability? findTestabilityInTree(Object element, {bool findInAncestors = true}) =>
      _testabilityGetter?.findTestabilityInTree(this, element, findInAncestors);
}

/// The providers of [Testability]. The platform's one registers the
/// application's root components.
List<Object> provideTestability(GetTestability Function() getter) {
  registerInjectable(const InjectableDef<TestabilityRegistry>(
      token: TestabilityRegistry, factory: TestabilityRegistry.new, providedIn: 'platform'));
  return [
    FactoryProvider(TESTABILITY_GETTER, getter),
    FactoryProvider(
        Testability,
        () => Testability(inject<NgZone>(NgZone), inject<TestabilityRegistry>(TestabilityRegistry),
            inject<GetTestability>(TESTABILITY_GETTER))),
    FactoryProvider(APP_BOOTSTRAP_LISTENER, () {
      final testability = inject<Testability>(Testability);
      final registry = inject<TestabilityRegistry>(TestabilityRegistry);
      return (ComponentRef<Object?> ref) {
        final element = ref.hostElement;
        registry.registerApplication(element, testability);
        ref.onDestroy(() => registry.unregisterApplication(element));
      };
    }, multi: true),
  ];
}
