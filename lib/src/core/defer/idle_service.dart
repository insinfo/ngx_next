// Port of angular/packages/core/src/defer/idle_service.ts and
// idle_scheduler.ts.
import 'dart:collection';

import '../application_ref.dart' show ApplicationRef;
import '../di/injector.dart';
import '../zone/ng_zone.dart';
import 'triggers_vm.dart' if (dart.library.js_interop) 'triggers_web.dart' as platform;

/// The time left in an idle period of the browser (`IdleDeadline`).
abstract interface class IdleDeadline {
  /// Whether the callback runs because its timeout expired.
  bool get didTimeout;

  /// The estimated milliseconds left.
  double timeRemaining();
}

/// Schedules callbacks for when the browser is idle: used by `@defer (on
/// idle)` and `onIdle`. Replace it with [provideIdleServiceWith].
abstract interface class IdleService {
  /// Schedules [callback]; returns an id for [cancelOnIdle]. [timeout] is
  /// the longest time to wait, in milliseconds.
  ///
  /// The callbacks registered together run until the time of the deadline
  /// given to [callback], if any, is over; the others wait for the next call.
  int requestOnIdle(void Function([IdleDeadline? deadline]) callback, {int? timeout});

  void cancelOnIdle(int id);
}

// ignore: constant_identifier_names
const InjectionToken<IdleService> IDLE_SERVICE =
    InjectionToken<IdleService>('IDLE_SERVICE', providedIn: 'root', factory: platform.PlatformIdleService.new);

/// Uses the [IdleService] provided as [useExisting] instead of the platform's.
EnvironmentProviders provideIdleServiceWith(Object useExisting) =>
    EnvironmentProviders([ExistingProvider(IDLE_SERVICE, useExisting)]);

/// The callbacks with the same timeout, run by one request.
class _IdleBucket {
  int? idleId;
  final LinkedHashSet<void Function()> queue = LinkedHashSet<void Function()>.identity();
}

/// Batches the idle callbacks of `@defer` blocks, so that blocks inside a loop
/// do not make a request each. Callbacks with different timeouts are in
/// different batches.
class IdleScheduler {
  IdleScheduler(this._idleService, this._ngZone, this._tick);

  final IdleService _idleService;
  final NgZone? _ngZone;

  /// Checks the views changed by a callback.
  final void Function() _tick;

  final Map<int?, _IdleBucket> _buckets = {};
  final Map<void Function(), int?> _timeouts = Map<void Function(), int?>.identity();

  void add(void Function() callback, {int? timeout}) {
    _timeouts[callback] = timeout;
    final bucket = _buckets[timeout] ??= _IdleBucket();
    bucket.queue.add(callback);
    _schedule(bucket, timeout);
  }

  void remove(void Function() callback) {
    if (!_timeouts.containsKey(callback)) return;
    final timeout = _timeouts.remove(callback);
    final bucket = _buckets[timeout];
    if (bucket == null) return;
    bucket.queue.remove(callback);
    if (bucket.queue.isEmpty) {
      _cancel(bucket);
      _buckets.remove(timeout);
    }
  }

  void _schedule(_IdleBucket bucket, int? timeout) {
    if (bucket.idleId != null) return;
    final zone = _ngZone;
    bucket.idleId = _idleService.requestOnIdle(
        ([deadline]) => zone == null ? _run(bucket, timeout, deadline) : zone.run(() => _run(bucket, timeout, deadline)),
        timeout: timeout);
  }

  void _run(_IdleBucket bucket, int? timeout, IdleDeadline? deadline) {
    final queue = bucket.queue;
    try {
      // `idleId` stays set meanwhile: a callback may add others, which run
      // now too if there is time, without another request.
      while (queue.isNotEmpty) {
        final callback = queue.first;
        try {
          callback();
          // The time the new view takes to be checked counts.
          _tick();
        } finally {
          queue.remove(callback);
          _timeouts.remove(callback);
        }
        if (deadline != null && deadline.timeRemaining() == 0 && !deadline.didTimeout) break;
      }
    } finally {
      bucket.idleId = null;
      if (queue.isNotEmpty) {
        _schedule(bucket, timeout);
      } else if (identical(_buckets[timeout], bucket)) {
        _buckets.remove(timeout);
      }
    }
  }

  void _cancel(_IdleBucket bucket) {
    final id = bucket.idleId;
    if (id == null) return;
    _idleService.cancelOnIdle(id);
    bucket.idleId = null;
  }

  void destroy() {
    _buckets.values.forEach(_cancel);
    _buckets.clear();
    _timeouts.clear();
  }
}

/// The [IdleScheduler] of the application.
const InjectionToken<IdleScheduler> idleSchedulerToken =
    InjectionToken<IdleScheduler>('IdleScheduler', providedIn: 'root', factory: _createIdleScheduler);

IdleScheduler _createIdleScheduler() {
  final app = inject<ApplicationRef?>(ApplicationRef, optional: true);
  final scheduler = IdleScheduler(
      inject<IdleService>(IDLE_SERVICE), inject<NgZone?>(NgZone, optional: true), app?.tickWhereDirty ?? () {});
  inject<DestroyRef>(DestroyRef).onDestroy(scheduler.destroy);
  return scheduler;
}
