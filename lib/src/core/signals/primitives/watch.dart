/// Port of `@angular/core/primitives/signals/src/watch.ts`.
///
/// In Angular `createWatch` returns a separate `Watch` object referencing the
/// node through `[SIGNAL]`. In Dart [WatchNode] implements [Watch] directly
/// (one allocation); [Watch.node] replaces `[SIGNAL]`.
library;

import 'graph.dart';

/// A cleanup function that can be optionally registered from the watch logic.
/// If registered, it runs before the next watch execution.
typedef WatchCleanupFn = void Function();

/// A callback passed to the watch function to register cleanup logic.
typedef WatchCleanupRegisterFn = void Function(WatchCleanupFn cleanupFn);

/// A reactive watcher driven by a user-supplied scheduling hook.
abstract class Watch {
  /// Marks the watch dirty (and schedules it).
  void notify();

  /// Execute the reactive expression in the context of this watch. Should be
  /// called by the user scheduling algorithm when `schedule` is called.
  void run();

  /// Runs the currently registered cleanup function.
  void cleanup();

  /// Destroy the watcher: disconnect it from the reactive graph and mark it as
  /// destroyed so subsequent run and notify operations are no-ops.
  void destroy();

  /// The underlying reactive node (Angular's `[SIGNAL]`).
  WatchNode get node;
}

void _noopCleanupFn() {}

/// The reactive node behind a [Watch].
class WatchNode extends ReactiveNode implements Watch {
  WatchNode(this.fn, this.schedule, bool allowSignalWrites)
      : super(consumerIsAlwaysLive: true) {
    consumerAllowSignalWrites = allowSignalWrites;
  }

  void Function(WatchCleanupRegisterFn onCleanup)? fn;
  void Function(Watch watch)? schedule;
  WatchCleanupFn cleanupFn = _noopCleanupFn;

  late final WatchCleanupRegisterFn _registerOnCleanup = _setCleanup;

  void _setCleanup(WatchCleanupFn cleanupFn) {
    this.cleanupFn = cleanupFn;
  }

  @override
  WatchNode get node => this;

  /// Whether [destroy] has been called.
  bool get isDestroyed => fn == null && schedule == null;

  @override
  void consumerMarkedDirty() {
    final s = schedule;
    if (s != null) s(this);
  }

  @override
  void notify() => consumerMarkDirty(this);

  @override
  void run() {
    final f = fn;
    // Trying to run a destroyed watch is a no-op.
    if (f == null) return;

    if (isInNotificationPhase()) {
      throw StateError(
        'Schedulers cannot synchronously execute watches while scheduling.',
      );
    }

    dirty = false;
    if (version > 0 && !consumerPollProducersForChange(this)) return;
    version++;

    final prevConsumer = consumerBeforeComputation(this);
    try {
      cleanupFn();
      cleanupFn = _noopCleanupFn;
      f(_registerOnCleanup);
    } finally {
      consumerAfterComputation(this, prevConsumer);
    }
  }

  @override
  void cleanup() => cleanupFn();

  @override
  void destroy() {
    if (!isDestroyed) {
      consumerDestroy(this); // disconnect watcher from the reactive graph
      cleanupFn();

      // Nullify references to the integration functions to mark as destroyed.
      fn = null;
      schedule = null;
      cleanupFn = _noopCleanupFn;
    }
  }
}

/// Creates a [Watch]. Watches are not scheduled by default: call
/// [Watch.notify] or [Watch.run] to start them.
Watch createWatch(
  void Function(WatchCleanupRegisterFn onCleanup) fn,
  void Function(Watch watch) schedule,
  bool allowSignalWrites,
) =>
    WatchNode(fn, schedule, allowSignalWrites);
