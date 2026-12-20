// Port of angular/packages/core/src/zone/ng_zone.ts on top of Dart zones
// (dart:async `Zone` / `ZoneSpecification`) instead of Zone.js.
//
// Mapping of the Zone.js hooks Angular forks its inner zone with:
//
// * `onInvoke` / `onInvokeTask` -> the `run`, `runUnary` and `runBinary`
//   handlers. In Dart every callback that executes in a zone (a `zone.run`,
//   a timer or microtask callback, a `Future.then` continuation, a stream
//   listener, an `await` resumption) enters it through one of these, so each
//   is an "enter/leave" of the Angular zone, exactly like a Zone.js task
//   invocation. Event tasks are the callbacks bound with
//   [bindEventListenerToZone] (DOM listeners registered by the renderer) and
//   [NgZone.runTask].
// * `onHasTask(microTask)` -> the `scheduleMicrotask` handler counts the
//   microtasks scheduled in the zone (and its descendants) and decrements
//   the count when each one has run.
// * `onHasTask(macroTask)` -> the `createTimer` / `createPeriodicTimer`
//   handlers: a one-shot timer is pending until it fires or is cancelled, a
//   periodic timer until it is cancelled (like `setTimeout` /
//   `setInterval` under Zone.js).
// * `onHandleError` -> the `handleUncaughtError` handler.
//
// Semantic differences with Zone.js (Dart has no monkey-patched globals):
//
// * Macrotasks are Dart timers only (`Timer`, `Timer.periodic`,
//   `Future.delayed`, `Stream.periodic`, ...). I/O, HTTP requests and
//   JS-interop callbacks (`setTimeout`/`requestAnimationFrame` called through
//   package:web) are not macrotasks; the framework's HttpClient keeps the
//   application unstable through `PendingTasks` instead, so `whenStable` and
//   SSR still wait for requests.
// * JS-interop callbacks do not carry Dart zones: a callback handed to a
//   browser API through `.toJS` runs in the root zone unless it was bound
//   with `Zone.current.bindCallback` (as the renderer does for listeners).
// * A `Future` schedules the microtask that runs its listeners in the zone
//   the *future* was created in, not in the zone of the listener. Listeners
//   registered in the Angular zone on a future created outside of it still
//   run inside the Angular zone (and trigger change detection when they
//   leave it), but that microtask is not counted in [hasPendingMicrotasks]:
//   each such listener is its own "turn" (`onMicrotaskEmpty` / `onStable`
//   after each), where Zone.js would batch them with the other microtasks of
//   the same drain.
// * In Zone.js a one-shot macrotask stops being pending after its callback
//   has run and the zone has checked for stability; here it stops being
//   pending right after the callback, before the stability check, so
//   [hasPendingMacrotasks] is already false in `onStable` when the last timer
//   fires.
// * Listeners of the events run in the zone they subscribed in (the Dart
//   `Stream` contract); an RxJS subscriber runs in the zone that emits. A
//   listener subscribed inside the Angular zone thus re-enters it while
//   `onStable` is delivered; that re-entry does not re-run the stability
//   check (Angular has a TODO for the same re-entry, which recurses there).
// * Errors are reported to `onError` and to the application's ErrorHandler;
//   they reach the parent zone only when nobody observes them (Zone.js always
//   gives the parent zone a look, but a Dart parent zone treats them as
//   uncaught and fails the program or test).
// * `runTask` and `runGuarded` return null when the callback throws (the
//   error goes to `onError`), `undefined` in Angular.
import 'dart:async';

import '../event_emitter.dart';
import '../util/callback_scheduler.dart';
import 'async_stack_tagging.dart';
import 'long_stack_trace.dart';

const bool _production = bool.fromEnvironment('ngx.prod');

/// Zone value marking the Angular zone (Angular's `isAngularZone` property).
const Object _isAngularZoneKey = _ZoneKey('isAngularZone');

class _ZoneKey {
  const _ZoneKey(this.name);
  final String name;
  @override
  String toString() => 'NgZone.$name';
}

/// An injectable service for executing work inside or outside of the
/// Angular zone (Angular's `NgZone`).
///
/// Code that runs inside the zone (and the timers, microtasks, futures and
/// stream listeners it schedules) makes the zone unstable; when it has no
/// more microtasks to run it emits [onMicrotaskEmpty], which makes a
/// zone-based application (`provideZoneChangeDetection()`) run change
/// detection. Work that does not need it can run in
/// [runOutsideAngular] and re-enter with [run].
abstract class NgZone {
  /// Creates the Angular zone as a child of the current zone.
  ///
  /// [shouldCoalesceEventChangeDetection] delays the stability check after
  /// event tasks to the next animation frame (racing a timer), so events
  /// bubbling through several listeners cause a single change detection.
  /// [shouldCoalesceRunChangeDetection] does the same for every entry in the
  /// zone (and supersedes the event option). [scheduleInRootZone] schedules
  /// that delayed check in the root zone instead of the parent zone.
  ///
  /// With [enableLongStackTrace], the stack trace an error is reported with
  /// goes on with those of the tasks that led to it: where the callback that
  /// threw it was scheduled, where the one that scheduled it was, etc. It
  /// has a cost for every callback, and has no effect in production.
  ///
  /// In development, the debugger of the browsers with `console.createTask`
  /// shows those traces too, with or without [enableLongStackTrace].
  factory NgZone({
    bool enableLongStackTrace = false,
    bool shouldCoalesceEventChangeDetection = false,
    bool shouldCoalesceRunChangeDetection = false,
    bool scheduleInRootZone = false,
  }) =>
      _AngularZone(
        longStackTraces: !_production && enableLongStackTrace ? LongStackTraces() : null,
        shouldCoalesceEventChangeDetection: shouldCoalesceEventChangeDetection,
        shouldCoalesceRunChangeDetection: shouldCoalesceRunChangeDetection,
        scheduleInRootZone: scheduleInRootZone,
      );

  /// Whether a microtask scheduled in the zone has not run yet (or a
  /// coalesced stability check is pending).
  bool get hasPendingMicrotasks;

  /// Whether a timer scheduled in the zone is pending.
  bool get hasPendingMacrotasks;

  /// Whether there are no outstanding microtasks or macrotasks.
  bool get isStable;

  /// Whether event-task change detection is coalesced.
  bool get shouldCoalesceEventChangeDetection;

  /// Whether every zone entry's change detection is coalesced.
  bool get shouldCoalesceRunChangeDetection;

  /// Notifies when code enters the Angular zone. This gets fired first on VM
  /// turn.
  EventEmitter<void> get onUnstable;

  /// Notifies when there are no more microtasks enqueued in the current VM
  /// turn. This is a hint for Angular to do change detection, which may
  /// enqueue more microtasks; it can thus fire several times per VM turn.
  EventEmitter<void> get onMicrotaskEmpty;

  /// Notifies when the last [onMicrotaskEmpty] has run and there are no more
  /// microtasks, which implies we are about to relinquish the VM turn. Emitted
  /// outside the Angular zone.
  EventEmitter<void> get onStable;

  /// Notifies that an error has been delivered. Emitted outside the Angular
  /// zone.
  EventEmitter<Object> get onError;

  /// Whether the current code runs within an Angular zone.
  static bool isInAngularZone() => Zone.current[_isAngularZoneKey] == true;

  /// Throws if the current code does not run within an Angular zone.
  static void assertInAngularZone() {
    if (!isInAngularZone()) {
      throw StateError('NG0909: Expected to be in Angular Zone, but it is not!');
    }
  }

  /// Throws if the current code runs within an Angular zone.
  static void assertNotInAngularZone() {
    if (isInAngularZone()) {
      throw StateError('NG0909: Expected to not be in Angular Zone, but it is!');
    }
  }

  /// Executes [fn] synchronously within the Angular zone and returns its
  /// result. Tasks scheduled from [fn] run in the Angular zone too.
  ///
  /// A synchronous error is rethrown and not reported via [onError].
  R run<R>(R Function() fn);

  /// Executes [fn] synchronously within the Angular zone as an event task
  /// (subject to event coalescing) and returns its result.
  ///
  /// A synchronous error is reported via [onError] and null is returned
  /// (like a Zone.js task, whose errors go to the zone's error handler).
  R? runTask<R>(R Function() fn, [String? name]);

  /// Same as [run], except that a synchronous error is reported via [onError]
  /// (and null returned) instead of being rethrown.
  R? runGuarded<R>(R Function() fn);

  /// Executes [fn] synchronously in the Angular zone's parent zone and
  /// returns its result: work that does not trigger change detection.
  /// Tasks scheduled from [fn] run outside the Angular zone too.
  R runOutsideAngular<R>(R Function() fn);
}

/// A [NgZone] that does nothing: functions run in the current zone and the
/// events never fire. The zoneless default (Angular's `NoopNgZone`).
class NoopNgZone implements NgZone {
  NoopNgZone();

  @override
  bool get hasPendingMicrotasks => false;
  @override
  bool get hasPendingMacrotasks => false;
  @override
  bool get isStable => true;
  @override
  bool get shouldCoalesceEventChangeDetection => false;
  @override
  bool get shouldCoalesceRunChangeDetection => false;

  @override
  final EventEmitter<void> onUnstable = EventEmitter<void>();
  @override
  final EventEmitter<void> onMicrotaskEmpty = EventEmitter<void>();
  @override
  final EventEmitter<void> onStable = EventEmitter<void>();
  @override
  final EventEmitter<Object> onError = EventEmitter<Object>();

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  R run<R>(R Function() fn) => fn();

  @override
  R? runGuarded<R>(R Function() fn) => fn();

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  R runOutsideAngular<R>(R Function() fn) => fn();

  @override
  R? runTask<R>(R Function() fn, [String? name]) => fn();
}

/// Whether the current zone is [ngZone]'s inner zone or one of its
/// descendants (including another Angular zone forked from it). Always false
/// for a [NoopNgZone]. Port of `ChangeDetectionSchedulerImpl.isInNgZone`.
bool isInNgZone(NgZone ngZone) => isZoneInNgZone(ngZone, Zone.current);

/// Whether [zone] is [ngZone]'s inner zone or one of its descendants (see
/// [isInNgZone]), e.g. the zone a timer is created in, as given to a parent
/// zone's `createTimer` handler.
bool isZoneInNgZone(NgZone ngZone, Zone zone) {
  if (ngZone is! _AngularZone) return false;
  final inner = ngZone._inner;
  Zone? current = zone;
  while (current != null) {
    if (identical(current, inner)) return true;
    current = current.parent;
  }
  return false;
}

/// Whether [ngZone] has one-shot timers to run: the macrotasks of ngdart's
/// `NgZone`, which leaves the periodic timers out.
bool hasPendingOneShotTimers(NgZone ngZone) => ngZone is _AngularZone
    ? ngZone._macrotaskCount > ngZone._periodicTimerCount
    : ngZone.hasPendingMacrotasks;

/// Whether [ngZone] is running the code of a turn (ngdart's
/// `NgZone.isRunning`): unlike [NgZone.isStable], not while it notifies
/// [NgZone.onMicrotaskEmpty], which runs change detection.
bool isNgZoneRunning(NgZone ngZone) => ngZone is _AngularZone ? ngZone._isRunning : !ngZone.isStable;

/// Runs [fn] in [ngZone] as the change detection scheduler's tick: run
/// coalescing does not delay the stability check of this entry, so the zone
/// scheduler sees the tick running and does not tick again (Angular passes
/// `__scheduler_tick__` apply args for the same purpose). Entries nested in
/// the tick (listeners that subscribed inside the zone re-enter it) do not
/// delay it either.
R runSchedulerTick<R>(NgZone ngZone, R Function() fn) {
  if (ngZone is _AngularZone) {
    ngZone._schedulerTickDepth++;
    try {
      return ngZone._inner.run(fn);
    } finally {
      ngZone._schedulerTickDepth--;
    }
  }
  return ngZone.run(fn);
}

/// Registers [listener] for the errors delivered to [ngZone], with their
/// stack traces ([NgZone.onError] only carries the error, as in Angular).
/// Returns a function removing the listener.
void Function() listenToNgZoneErrors(NgZone ngZone, void Function(Object error, StackTrace stackTrace) listener) {
  if (ngZone is _AngularZone) {
    ngZone._errorListeners.add(listener);
    return () => ngZone._errorListeners.remove(listener);
  }
  final sub = ngZone.onError.listen((e) => listener(e, StackTrace.empty));
  return sub.cancel;
}

/// Binds an event listener to the current zone, the way Zone.js patches
/// `addEventListener`: it runs in the zone that registered it. In an Angular
/// zone it runs as an event task (subject to event coalescing); errors go
/// to the zone's error handler. Returns [callback] itself in the root zone,
/// so nothing is paid without zones.
void Function(E) bindEventListenerToZone<E>(void Function(E event) callback) {
  final zone = Zone.current;
  if (identical(zone, Zone.root)) return callback;
  final registered = zone.registerUnaryCallback<void, E>(callback);
  // Zone values are inherited: this is the innermost Angular zone, if any.
  final angular = zone[_ngZoneKey];
  if (angular is _AngularZone) {
    return (E event) {
      angular._eventTaskPending = true;
      try {
        zone.runUnaryGuarded<E>(registered, event);
      } finally {
        angular._eventTaskPending = false;
      }
    };
  }
  return (E event) => zone.runUnaryGuarded<E>(registered, event);
}

const Object _ngZoneKey = _ZoneKey('instance');

final class _AngularZone implements NgZone {
  _AngularZone({
    required LongStackTraces? longStackTraces,
    required bool shouldCoalesceEventChangeDetection,
    required bool shouldCoalesceRunChangeDetection,
    required this.scheduleInRootZone,
  })  : _outer = Zone.current,
        _longStackTraces = longStackTraces,
        // With run coalescing all tasks (event tasks included) are
        // coalesced, so the event option is not needed.
        shouldCoalesceEventChangeDetection = !shouldCoalesceRunChangeDetection && shouldCoalesceEventChangeDetection,
        shouldCoalesceRunChangeDetection = shouldCoalesceRunChangeDetection {
    // Not created in production, so that its code is removed.
    final tagging = _production ? null : AsyncStackTagging.ofConsole();
    final tagged = tagging?.fork(_outer) ?? _outer;
    _inner = (_longStackTraces?.fork(tagged) ?? tagged).fork(
      specification: ZoneSpecification(
        run: _onRun,
        runUnary: _onRunUnary,
        runBinary: _onRunBinary,
        scheduleMicrotask: _onScheduleMicrotask,
        createTimer: _onCreateTimer,
        createPeriodicTimer: _onCreatePeriodicTimer,
        handleUncaughtError: _onHandleUncaughtError,
      ),
      zoneValues: {_isAngularZoneKey: true, _ngZoneKey: this},
    );
  }

  final Zone _outer;
  late final Zone _inner;

  /// Null unless long stack traces are enabled.
  final LongStackTraces? _longStackTraces;

  @override
  final bool shouldCoalesceEventChangeDetection;
  @override
  final bool shouldCoalesceRunChangeDetection;

  /// Whether the coalesced stability check is scheduled in the root zone.
  final bool scheduleInRootZone;

  @override
  final EventEmitter<void> onUnstable = EventEmitter<void>();
  @override
  final EventEmitter<void> onMicrotaskEmpty = EventEmitter<void>();
  @override
  final EventEmitter<void> onStable = EventEmitter<void>();
  @override
  final EventEmitter<Object> onError = EventEmitter<Object>();

  final List<void Function(Object, StackTrace)> _errorListeners = [];

  int _nesting = 0;
  int _microtaskCount = 0;
  int _macrotaskCount = 0;
  int _periodicTimerCount = 0;

  /// Raw microtask state (`_hasPendingMicrotasks` in Angular).
  bool _hasPendingMicrotasksRaw = false;
  bool _hasPendingMicrotasks = false;
  bool _isStable = true;

  // False from the moment the turn has no code left to run: change detection
  // and the `onStable` listeners are not part of it.
  bool _isRunning = false;
  bool _callbackScheduled = false;
  bool _isCheckStableRunning = false;

  /// True while [onStable] is being delivered (see the file comment).
  bool _emittingStable = false;

  /// Set right before entering the zone for an event task; consumed by the
  /// run handler of that entry.
  bool _eventTaskPending = false;

  /// Depth of [runSchedulerTick] calls.
  int _schedulerTickDepth = 0;

  @override
  bool get hasPendingMicrotasks => _hasPendingMicrotasks;
  @override
  bool get hasPendingMacrotasks => _macrotaskCount > 0;
  @override
  bool get isStable => _isStable;

  @override
  R run<R>(R Function() fn) => _inner.run(fn);

  @override
  R? runGuarded<R>(R Function() fn) {
    try {
      return _inner.run(fn);
    } catch (e, st) {
      _inner.handleUncaughtError(e, st);
      return null;
    }
  }

  @override
  R? runTask<R>(R Function() fn, [String? name]) {
    _eventTaskPending = true;
    try {
      return _inner.run(fn);
    } catch (e, st) {
      _inner.handleUncaughtError(e, st);
      return null;
    } finally {
      _eventTaskPending = false;
    }
  }

  @override
  R runOutsideAngular<R>(R Function() fn) => _outer.run(fn);

  // -- zone specification ----------------------------------------------------

  /// Port of `onInvoke` / `onInvokeTask`: called before an entry; returns
  /// whether the entry must delay the stability check (coalescing).
  @pragma('vm:prefer-inline')
  bool _enter() {
    final eventTask = _eventTaskPending;
    _eventTaskPending = false;
    _onEnter();
    return (shouldCoalesceEventChangeDetection && eventTask) ||
        // Do not delay the scheduler's tick: the zone scheduler must see it
        // running when the stability check runs synchronously on leave.
        (shouldCoalesceRunChangeDetection && _schedulerTickDepth == 0);
  }

  @pragma('vm:prefer-inline')
  void _leave(bool delay) {
    if (delay) _delayChangeDetectionForEvents();
    _onLeave();
  }

  R _onRun<R>(Zone self, ZoneDelegate parent, Zone zone, R Function() f) {
    final delay = _enter();
    try {
      return parent.run(zone, f);
    } finally {
      _leave(delay);
    }
  }

  R _onRunUnary<R, T>(Zone self, ZoneDelegate parent, Zone zone, R Function(T) f, T arg) {
    final delay = _enter();
    try {
      return parent.runUnary(zone, f, arg);
    } finally {
      _leave(delay);
    }
  }

  R _onRunBinary<R, T1, T2>(Zone self, ZoneDelegate parent, Zone zone, R Function(T1, T2) f, T1 arg1, T2 arg2) {
    final delay = _enter();
    try {
      return parent.runBinary(zone, f, arg1, arg2);
    } finally {
      _leave(delay);
    }
  }

  void _onScheduleMicrotask(Zone self, ZoneDelegate parent, Zone zone, void Function() f) {
    if (_microtaskCount++ == 0) _setHasPendingMicrotasks(true);
    parent.scheduleMicrotask(zone, () {
      try {
        f();
      } finally {
        if (--_microtaskCount == 0) _setHasPendingMicrotasks(false);
      }
    });
  }

  /// Port of the `onHasTask(microTask)` branch.
  void _setHasPendingMicrotasks(bool value) {
    _hasPendingMicrotasksRaw = value;
    _updateMicroTaskStatus();
    _checkStable();
  }

  Timer _onCreateTimer(Zone self, ZoneDelegate parent, Zone zone, Duration duration, void Function() f) {
    final task = _MacroTask(this);
    task._timer = parent.createTimer(zone, duration, () {
      try {
        f();
      } finally {
        task._done();
      }
    });
    return task;
  }

  Timer _onCreatePeriodicTimer(
      Zone self, ZoneDelegate parent, Zone zone, Duration period, void Function(Timer timer) f) {
    final task = _MacroTask(this, periodic: true);
    // Pending until cancelled, like `setInterval` under Zone.js.
    task._timer = parent.createPeriodicTimer(zone, period, (_) => f(task));
    return task;
  }

  void _onHandleUncaughtError(Zone self, ZoneDelegate parent, Zone zone, Object error, StackTrace stackTrace) {
    final trace = _longStackTraces?.longStackTrace(stackTrace) ?? stackTrace;
    final observed = onError.hasListeners || _errorListeners.isNotEmpty;
    runOutsideAngular(() {
      onError.emit(error);
      for (final listener in List<void Function(Object, StackTrace)>.of(_errorListeners)) {
        listener(error, trace);
      }
    });
    if (!observed) parent.handleUncaughtError(zone, error, trace);
  }

  // -- Angular's zone logic ----------------------------------------------------

  void _onEnter() {
    _nesting++;
    if (_isStable) {
      _isStable = false;
      _isRunning = true;
      onUnstable.emit(null);
    }
  }

  void _onLeave() {
    _nesting--;
    _checkStable();
  }

  void _checkStable() {
    if (_nesting == 0 && !_hasPendingMicrotasks && !_isStable && !_emittingStable) {
      try {
        _nesting++;
        _isRunning = false;
        onMicrotaskEmpty.emit(null);
      } finally {
        _nesting--;
        if (!_hasPendingMicrotasks) {
          _emittingStable = true;
          try {
            runOutsideAngular(() => onStable.emit(null));
          } finally {
            _emittingStable = false;
            _isStable = true;
          }
        }
      }
    }
  }

  void _delayChangeDetectionForEvents() {
    // `_isCheckStableRunning`: with run coalescing, the `run` of an
    // onMicrotaskEmpty listener must not schedule another check.
    if (_isCheckStableRunning || _callbackScheduled) return;
    _callbackScheduled = true;
    void scheduleCheckStable() {
      scheduleCallbackWithRafRace(() {
        _callbackScheduled = false;
        _updateMicroTaskStatus();
        _isCheckStableRunning = true;
        try {
          _checkStable();
        } finally {
          _isCheckStableRunning = false;
        }
      });
    }

    if (scheduleInRootZone) {
      Zone.root.run(scheduleCheckStable);
    } else {
      _outer.run(scheduleCheckStable);
    }
    _updateMicroTaskStatus();
  }

  void _updateMicroTaskStatus() {
    _hasPendingMicrotasks = _hasPendingMicrotasksRaw ||
        ((shouldCoalesceEventChangeDetection || shouldCoalesceRunChangeDetection) && _callbackScheduled);
  }
}

/// A timer scheduled in the Angular zone: a pending macrotask until it fires
/// (one-shot) or is cancelled.
final class _MacroTask implements Timer {
  _MacroTask(this._zone, {this.periodic = false}) {
    _zone._macrotaskCount++;
    if (periodic) _zone._periodicTimerCount++;
  }

  final bool periodic;

  final _AngularZone _zone;
  late final Timer _timer;
  bool _pending = true;

  void _done() {
    if (!_pending) return;
    _pending = false;
    _zone._macrotaskCount--;
    if (periodic) _zone._periodicTimerCount--;
  }

  @override
  void cancel() {
    _timer.cancel();
    _done();
  }

  @override
  bool get isActive => _timer.isActive;

  @override
  int get tick => _timer.tick;
}
