/// Port of the idea behind `render3/reactive_lview_consumer.ts`: the reactive
/// consumer a view runs its template update function in.
///
/// Angular pools consumers and stores them on the `LView`; here the view owns
/// a [ReactiveViewConsumer] and is notified through [onDirty].
library;

import 'primitives/graph.dart';

/// A live consumer a view runs its update (template) function inside.
///
/// Every signal read during [run] becomes a dependency. When one of those
/// signals changes, [onDirty] is invoked (once per clean -> dirty transition).
/// The framework uses it to mark the view for check and schedule a tick.
///
/// Dependencies are rebuilt on every [run]: producers that are no longer read
/// are unsubscribed automatically.
///
/// [onDirty] is called during the notification phase: it must not read
/// signals or run views synchronously; it should only flag/schedule work.
///
/// As in Angular templates, writing to signals inside [run] throws unless
/// `allowSignalWrites` is `true`.
class ReactiveViewConsumer extends ReactiveNode {
  ReactiveViewConsumer(
    this.onDirty, {
    String? debugName,
    bool allowSignalWrites = false,
  }) : super(consumerIsAlwaysLive: true) {
    this.debugName = debugName;
    consumerAllowSignalWrites = allowSignalWrites;
  }

  /// Called when a dependency read during the last [run] changes.
  void Function() onDirty;

  bool _destroyed = false;

  /// Whether [destroy] has been called.
  bool get isDestroyed => _destroyed;

  /// Whether a dependency notified a change since the last [run].
  bool get isDirty => dirty;

  /// Whether the consumer currently depends on any producer.
  bool get hasProducers => producers != null;

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.template;

  @override
  void consumerMarkedDirty() {
    onDirty();
  }

  /// Angular's refresh guard (`consumer.dirty &&
  /// consumerPollProducersForChange(consumer)`): `true` if the consumer was
  /// notified *and* one of its dependencies really produced a new value (a
  /// computed may have recomputed to an equal value).
  bool pollProducersForChange() =>
      dirty && consumerPollProducersForChange(this);

  /// Runs [fn] with this consumer as the active consumer, tracking the
  /// signals it reads. Marks the consumer clean before running (as Angular
  /// does before refreshing a view), so changes made during [fn] re-dirty it.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  R run<R>(R Function() fn) {
    if (_destroyed) _throwDestroyed();
    dirty = false;
    final prevConsumer = consumerBeforeComputation(this);
    try {
      return fn();
    } finally {
      consumerAfterComputation(this, prevConsumer);
    }
  }

  /// Starts tracking (Angular's `consumerBeforeComputation` in
  /// `refreshView`); returns the previous consumer for [leave]. Used when the
  /// tracked section spans more than one call (template, host bindings).
  ReactiveNode? enter() {
    if (_destroyed) _throwDestroyed();
    dirty = false;
    return consumerBeforeComputation(this);
  }

  /// Ends tracking started with [enter].
  void leave(ReactiveNode? prevConsumer) => consumerAfterComputation(this, prevConsumer);

  /// Disconnects the consumer from every producer. [onDirty] will no longer
  /// be called.
  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    consumerDestroy(this);
  }

  static Never _throwDestroyed() {
    throw StateError('ReactiveViewConsumer.run() called after destroy().');
  }
}
