// Port of angular/packages/core/src/change_detection/scheduling/
// ng_zone_scheduling.ts (provideZoneChangeDetection,
// NgZoneChangeDetectionScheduler, ZoneStablePendingTask, PROVIDED_NG_ZONE)
// and the tokens / provideZonelessChangeDetection of zoneless_scheduling.ts
// and zoneless_scheduling_impl.ts.
//
// Zoneless change detection stays the default. `provideZoneChangeDetection()`
// makes the application create an [NgZone] (on Dart zones), run bootstrap in
// it, tick whenever it has no more microtasks and stay unstable while it has
// pending timers. The change detection scheduler keeps working in hybrid
// mode: notifications from outside the Angular zone (a signal set in a
// `runOutsideAngular` callback, `markForCheck` from a JS-interop callback)
// still schedule a tick.
//
// `ignoreChangesOutsideZone` is not ported: Angular deprecated it in v18 and
// removed it in v21 (angular/angular#62700), so v22 has no such option.
import 'dart:async';

import '../di/injector.dart';
import '../view/change_detection_scheduler.dart';
import '../view/view.dart' show ErrorHandler;
import 'ng_zone.dart';

/// Whether zoneless change detection is enabled; false with
/// [provideZoneChangeDetection] (Angular's `ZONELESS_ENABLED`).
// ignore: constant_identifier_names
const InjectionToken<bool> ZONELESS_ENABLED = InjectionToken<bool>('Zoneless enabled', factory: _true);

/// Whether [provideZonelessChangeDetection] was used (Angular's
/// `PROVIDED_ZONELESS`).
// ignore: constant_identifier_names
const InjectionToken<bool> PROVIDED_ZONELESS = InjectionToken<bool>('Zoneless provided', factory: _false);

/// Whether [provideZoneChangeDetection] was used (Angular's
/// `PROVIDED_NG_ZONE`).
// ignore: constant_identifier_names
const InjectionToken<bool> PROVIDED_NG_ZONE = InjectionToken<bool>('provideZoneChangeDetection token', factory: _false);

/// Whether the change detection scheduler (and the coalesced stability check
/// of [NgZone]) schedule their callbacks in the root zone rather than outside
/// the Angular zone (Angular's `SCHEDULE_IN_ROOT_ZONE`).
// ignore: constant_identifier_names
const InjectionToken<bool> SCHEDULE_IN_ROOT_ZONE = InjectionToken<bool>('run changes outside zone in root');

/// Angular's `SCHEDULE_IN_ROOT_ZONE_DEFAULT`.
const bool scheduleInRootZoneDefault = false;

/// Whether only the [NgZone] runs change detection: notifications from
/// outside the Angular zone (`markForCheck` from a timer outside the zone,
/// a view attached by code outside the zone) do not schedule a tick.
///
/// Not an Angular option: AngularDart applications (lib/src/compat) set it,
/// since ngdart checked the application only when its zone stabilized.
// ignore: constant_identifier_names
const InjectionToken<bool> ZONE_ONLY_CHANGE_DETECTION =
    InjectionToken<bool>('change detection by the zone only', factory: _false);

bool _true() => true;
bool _false() => false;

/// Provides `NgZone`-based change detection (Angular's
/// `provideZoneChangeDetection`): changes made in timers, futures, streams
/// and event handlers that run in the Angular zone update the page without
/// signals or `markForCheck`.
///
/// [eventCoalescing]: events bubbling through several listeners (a click on
/// a button inside a clickable `div`) cause a single change detection, run
/// in the next animation frame. [runCoalescing]: every `NgZone.run` of an
/// event loop turn is coalesced the same way. [scheduleInRootZone] schedules
/// those callbacks in the root zone.
///
/// ```dart
/// bootstrapApplication(AppComponentNgDef, providers: [
///   provideZoneChangeDetection(eventCoalescing: true),
/// ]);
/// ```
EnvironmentProviders provideZoneChangeDetection({
  bool eventCoalescing = false,
  bool runCoalescing = false,
  bool? scheduleInRootZone,
}) =>
    EnvironmentProviders([
      const ValueProvider(PROVIDED_NG_ZONE, true),
      ...internalProvideZoneChangeDetection(
        ngZoneFactory: () => NgZone(
          enableLongStackTrace: ngZoneLongStackTraceDefault,
          shouldCoalesceEventChangeDetection: eventCoalescing,
          shouldCoalesceRunChangeDetection: runCoalescing,
          scheduleInRootZone: scheduleInRootZone ?? scheduleInRootZoneDefault,
        ),
        scheduleInRootZone: scheduleInRootZone,
      ),
    ]);

/// Angular enables long stack traces in dev mode (`getNgZoneOptions`).
const bool ngZoneLongStackTraceDefault = !bool.fromEnvironment('ngx.prod');

/// Port of `internalProvideZoneChangeDetection`: the zone, the zone-based
/// scheduler and the stability task, without [PROVIDED_NG_ZONE].
List<Object> internalProvideZoneChangeDetection({NgZone Function()? ngZoneFactory, bool? scheduleInRootZone}) => [
      const ValueProvider(ZONELESS_ENABLED, false),
      FactoryProvider(
          NgZone,
          ngZoneFactory ??
              () => NgZone(
                    enableLongStackTrace: ngZoneLongStackTraceDefault,
                    scheduleInRootZone: scheduleInRootZone ?? scheduleInRootZoneDefault,
                  )),
      EnvironmentInitializer(() {
        final scheduler = inject<NgZoneChangeDetectionScheduler?>(NgZoneChangeDetectionScheduler, optional: true);
        if (scheduler == null) {
          throw StateError('NG0402: A required Injectable was not found in the dependency injection tree. '
              'Zone change detection needs an application injector (bootstrapApplication / '
              'createApplication).');
        }
        scheduler.initialize();
      }),
      EnvironmentInitializer(() => inject<ZoneStablePendingTask>(ZoneStablePendingTask).initialize()),
      ValueProvider(SCHEDULE_IN_ROOT_ZONE, scheduleInRootZone ?? scheduleInRootZoneDefault),
    ];

/// Provides zoneless change detection (Angular's
/// `provideZonelessChangeDetection`). It is the default: this only records
/// that it was asked for, so that combining it with
/// [provideZoneChangeDetection] is reported in dev mode.
EnvironmentProviders provideZonelessChangeDetection() => EnvironmentProviders([
      ...provideZonelessChangeDetectionInternal(),
      const ValueProvider(PROVIDED_ZONELESS, true),
    ]);

/// Port of `provideZonelessChangeDetectionInternal` (the application
/// defaults).
List<Provider> provideZonelessChangeDetectionInternal() => [
      FactoryProvider(NgZone, NoopNgZone.new),
      const ValueProvider(ZONELESS_ENABLED, true),
    ];

/// Ticks the application whenever the Angular zone has no more microtasks
/// (Angular's `NgZoneChangeDetectionScheduler`).
class NgZoneChangeDetectionScheduler implements OnDestroy {
  /// [isApplicationTicking] and [tick] are the application's `_runningTick`
  /// and global `tick`.
  NgZoneChangeDetectionScheduler(
    this._zone,
    this._scheduler, {
    required bool Function() isApplicationTicking,
    required void Function() tick,
    required ErrorHandler errorHandler,
  })  : _isApplicationTicking = isApplicationTicking,
        _tick = tick,
        _errorHandler = errorHandler;

  final NgZone _zone;
  final ChangeDetectionScheduler _scheduler;
  final bool Function() _isApplicationTicking;
  final void Function() _tick;
  final ErrorHandler _errorHandler;
  StreamSubscription<void>? _onMicrotaskEmptySubscription;

  void initialize() {
    if (_onMicrotaskEmptySubscription != null) return;
    _onMicrotaskEmptySubscription = _zone.onMicrotaskEmpty.listen((_) {
      // `onMicrotaskEmpty` can happen *during* change detection: a
      // `zone.run` (Angular enters the zone this way while it flushes
      // effects, the scheduler for its own ticks) checks stability when it
      // leaves the zone.
      if (_scheduler.runningTick || _isApplicationTicking()) return;
      _zone.run(() {
        try {
          _tick();
        } catch (e, st) {
          _errorHandler.handleError(e, st);
        }
      });
    });
  }

  @override
  void ngOnDestroy() {
    _onMicrotaskEmptySubscription?.cancel();
    _onMicrotaskEmptySubscription = null;
  }
}

/// Keeps the application unstable ([PendingTasksInternal]) while the Angular zone is
/// unstable or has pending microtasks or timers (Angular's
/// `ZoneStablePendingTask`).
class ZoneStablePendingTask implements OnDestroy {
  ZoneStablePendingTask(this._zone, this._pendingTasks);

  final NgZone _zone;
  final PendingTasksInternal _pendingTasks;
  final List<StreamSubscription<void>> _subscriptions = [];
  bool _initialized = false;

  void initialize() {
    if (_initialized) return;
    _initialized = true;

    int? task;
    if (!_zone.isStable && !_zone.hasPendingMacrotasks && !_zone.hasPendingMicrotasks) {
      task = _pendingTasks.add();
    }

    _zone.runOutsideAngular(() {
      _subscriptions.add(_zone.onStable.listen((_) {
        NgZone.assertNotInAngularZone();
        // Check whether there are no pending macro/micro tasks in the next
        // tick to allow for NgZone to update the state.
        scheduleMicrotask(() {
          final id = task;
          if (id != null && !_zone.hasPendingMacrotasks && !_zone.hasPendingMicrotasks) {
            task = null;
            _pendingTasks.remove(id);
          }
        });
      }));
    });

    // Listeners run in the zone they subscribed in (Dart `Stream`), so
    // subscribe inside the Angular zone, where Angular's subscriber runs.
    _zone.run(() {
      _subscriptions.add(_zone.onUnstable.listen((_) {
        NgZone.assertInAngularZone();
        task ??= _pendingTasks.add();
      }));
    });
  }

  @override
  void ngOnDestroy() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
  }
}
