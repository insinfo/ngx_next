/// Root effects: port of `render3/reactivity/effect.ts` (root-effect part)
/// and `render3/reactivity/root_effect_scheduler.ts`.
///
/// Differences from Angular (no DI in this layer):
/// * Effects are scheduled through the replaceable [EffectScheduler.instance]
///   (Angular injects `EffectScheduler` and notifies the
///   `ChangeDetectionScheduler`). The default [MicrotaskEffectScheduler]
///   batches dirty effects and flushes them in a microtask. The framework's
///   zoneless change-detection scheduler can install its own scheduler (e.g.
///   a [QueueEffectScheduler] that it flushes during `tick`).
/// * Automatic cleanup uses a pluggable [DestroyRegistrar] (Angular uses the
///   injector's `DestroyRef`), see [setDestroyRegistrar].
/// * View effects (Angular's `createViewEffect`) are created by the view
///   layer through [viewEffectResolver]; this file only provides the
///   view-agnostic [ViewEffectNode].
/// * `afterRenderEffect` is in `render/after_render.dart`.
library;

import 'dart:async';
import 'dart:collection';

import 'api.dart' show assertNotInReactiveContext;
import 'primitives/effect.dart';
import 'primitives/graph.dart';

export 'primitives/effect.dart' show EffectCleanupFn, EffectCleanupRegisterFn;

/// A global reactive effect, which can be manually destroyed.
abstract class EffectRef {
  /// Shut down the effect, removing it from any upcoming scheduled executions.
  void destroy();
}

/// An effect that can be scheduled by an [EffectScheduler].
abstract class SchedulableEffect {
  /// Runs the effect (if its dependencies changed).
  void run();

  /// Whether the effect needs to run.
  bool get dirty;

  /// The zone the effect was created in, in which it runs.
  Zone get zone;
}

/// Registers [callback] to run when the current owner (component, injector,
/// ...) is destroyed and returns a function that unregisters it.
typedef DestroyRegistrar = void Function() Function(void Function() callback);

DestroyRegistrar? _destroyRegistrar;

/// Installs the [DestroyRegistrar] used by [effect] (and `streamToSignal`)
/// when `manualCleanup` is `false`, and returns the previous one. The
/// framework sets this while constructing components/services (the Dart
/// equivalent of an injection context providing `DestroyRef`).
DestroyRegistrar? setDestroyRegistrar(DestroyRegistrar? registrar) {
  final prev = _destroyRegistrar;
  _destroyRegistrar = registrar;
  return prev;
}

/// The currently installed [DestroyRegistrar], if any.
DestroyRegistrar? getDestroyRegistrar() => _destroyRegistrar;

/// Context resolvers installed by the framework so that [effect] picks the
/// scheduler and destroy hook of the *current injection context* (Angular
/// does `inject(EffectScheduler)` / `inject(DestroyRef)`). This keeps
/// concurrent applications (e.g. parallel SSR requests in one isolate)
/// isolated from each other. When a resolver returns null the global
/// fallbacks ([EffectScheduler.instance], [setDestroyRegistrar]) are used.
EffectScheduler? Function()? effectSchedulerResolver;
DestroyRegistrar? Function()? destroyRegistrarResolver;

/// Creates the effect of [fn] when the current injection context belongs to
/// a view (Angular: `inject(ViewContext)` succeeds and `effect()` calls
/// `createViewEffect`), or returns null for a root effect. Installed by the
/// framework.
ViewEffectNode? Function(void Function(EffectCleanupRegisterFn onCleanup) fn)? viewEffectResolver;

/// Schedules and runs root effects.
abstract class EffectScheduler {
  /// The scheduler used by newly created root effects. Replaceable (e.g. by
  /// the framework's change-detection scheduler).
  static EffectScheduler instance = MicrotaskEffectScheduler();

  /// Registers an effect (and schedules it if dirty).
  void add(SchedulableEffect e);

  /// Schedule the given effect to be executed at a later time.
  ///
  /// It is an error to attempt to execute any effects synchronously during a
  /// scheduling operation.
  void schedule(SchedulableEffect e);

  /// Run any scheduled effects.
  void flush();

  /// Remove a scheduled effect.
  void remove(SchedulableEffect e);
}

/// Port of Angular's `ZoneAwareEffectScheduler`: effects are kept in a FIFO
/// queue and [flush] runs dirty ones until none are left, each in the zone it
/// was created in ([SchedulableEffect.zone]). Angular keeps a queue per zone,
/// without an order between zones; one queue preserves it, and consecutive
/// effects of a zone share one entry into it.
///
/// Errors thrown by an effect are passed to [onError] (default:
/// `Zone.current.handleUncaughtError`) and do not prevent the remaining
/// effects from running.
class QueueEffectScheduler implements EffectScheduler {
  QueueEffectScheduler({this.onError});

  /// Error handler for effects that throw while being flushed.
  final void Function(Object error, StackTrace stackTrace)? onError;

  int _dirtyEffectCount = 0;
  final LinkedHashSet<SchedulableEffect> _queue =
      LinkedHashSet<SchedulableEffect>();

  /// Number of effects known to be dirty.
  int get dirtyEffectCount => _dirtyEffectCount;

  /// Whether any effect is waiting to run.
  bool get hasPendingEffects => _dirtyEffectCount > 0;

  @override
  void add(SchedulableEffect handle) {
    _queue.add(handle);
    schedule(handle);
  }

  @override
  void schedule(SchedulableEffect handle) {
    if (!handle.dirty) return;
    _dirtyEffectCount++;
  }

  @override
  void remove(SchedulableEffect handle) {
    if (!_queue.remove(handle)) return;
    if (handle.dirty) _dirtyEffectCount--;
  }

  @override
  void flush() {
    while (_dirtyEffectCount > 0) {
      final ranOneEffect = _flushQueue();
      // Safeguard against infinite looping if the dirty effect count gets out
      // of sync with the dirty flags.
      if (!ranOneEffect) _dirtyEffectCount = 0;
    }
  }

  bool _flushQueue() {
    var ranOneEffect = false;
    // Snapshot: effects may be added/removed while running (JS `Set`
    // iteration tolerates that, Dart's does not). Removed effects are skipped
    // and effects added during the pass are picked up by the next pass.
    final snapshot = _queue.toList(growable: false);
    var i = 0;

    // Runs the effects from [i] up to the first one of another zone.
    void runEffectsOf(Zone zone) {
      for (; i < snapshot.length; i++) {
        final handle = snapshot[i];
        if (!handle.dirty || !_queue.contains(handle)) continue;
        if (!identical(handle.zone, zone)) return;
        _dirtyEffectCount--;
        ranOneEffect = true;
        try {
          handle.run();
        } catch (e, st) {
          final handler = onError;
          if (handler != null) {
            handler(e, st);
          } else {
            Zone.current.handleUncaughtError(e, st);
          }
        }
      }
    }

    runEffectsOf(Zone.current);
    while (i < snapshot.length) {
      final handle = snapshot[i];
      if (!handle.dirty || !_queue.contains(handle)) {
        i++;
        continue;
      }
      final zone = handle.zone;
      if (identical(zone, Zone.current)) {
        runEffectsOf(zone);
      } else {
        zone.run(() => runEffectsOf(zone));
      }
    }
    return ranOneEffect;
  }
}

/// Default scheduler: batches dirty effects and flushes them in a single
/// microtask (`scheduleMicrotask`).
class MicrotaskEffectScheduler extends QueueEffectScheduler {
  MicrotaskEffectScheduler({super.onError});

  bool _flushScheduled = false;

  @override
  void schedule(SchedulableEffect handle) {
    super.schedule(handle);
    if (!_flushScheduled && _dirtyEffectCount > 0) {
      _flushScheduled = true;
      scheduleMicrotask(_flushFromMicrotask);
    }
  }

  void _flushFromMicrotask() {
    _flushScheduled = false;
    flush();
  }
}

/// Registers an "effect" that will be scheduled & executed whenever the
/// signals that it reads change.
///
/// [fn] receives an `onCleanup` callback to register cleanup functions, which
/// run (in reverse registration order) before the next run and on destroy.
/// Signal writes are allowed inside effects.
///
/// Unless [manualCleanup] is `true`, the effect is destroyed automatically
/// with the current owner when a [DestroyRegistrar] is installed (see
/// [setDestroyRegistrar]). Otherwise call [EffectRef.destroy].
///
/// The effect runs once initially (asynchronously, via
/// [EffectScheduler.instance]) and then whenever a dependency changes.
EffectRef effect(
  void Function(EffectCleanupRegisterFn onCleanup) fn, {
  bool manualCleanup = false,
  String? debugName,
}) {
  assertNotInReactiveContext(
    'effect',
    'Call `effect` outside of a reactive context. For example, schedule the '
        'effect inside the component constructor.',
  );

  final registrar = manualCleanup ? null : (destroyRegistrarResolver?.call() ?? _destroyRegistrar);

  final viewNode = viewEffectResolver?.call(fn);
  if (viewNode != null) {
    // A view effect: run by change detection of its view (and destroyed
    // with it), after the view's template update.
    viewNode.debugName = debugName;
    runPostProducerCreatedFn(viewNode);
    if (registrar != null) {
      viewNode.addDestroyFn(registrar(viewNode.destroy));
    }
    return viewNode;
  }

  final node = _RootEffectNode(fn, effectSchedulerResolver?.call() ?? EffectScheduler.instance);
  node.debugName = debugName;
  runPostProducerCreatedFn(node);

  if (registrar != null) {
    node.addDestroyFn(registrar(node.destroy));
  }

  node.scheduler.add(node);
  return node;
}

/// An effect attached to a view (port of Angular's `ViewEffectNode` /
/// `VIEW_EFFECT_NODE`): instead of being queued in an [EffectScheduler], it
/// marks its view for traversal when it becomes dirty and is run by the
/// view's change detection (`runEffectsInView`).
///
/// The view layer supplies [onDirty] (flag the view and notify the change
/// detection scheduler) and [onDestroy] (forget the effect).
final class ViewEffectNode extends BaseEffectNode with _EffectCleanups implements EffectRef, SchedulableEffect {
  ViewEffectNode(this.userFn, {required this.onDirty, required this.onDestroy});

  @override
  final void Function(EffectCleanupRegisterFn onCleanup) userFn;

  /// Called when the effect becomes dirty (Angular's `consumerMarkedDirty`
  /// of a view effect: `HasChildViewsToRefresh`, `markAncestorsForTraversal`,
  /// `notifier.notify(ViewEffect)`).
  final void Function(ViewEffectNode node) onDirty;

  /// Called once when the effect is destroyed, to detach it from its view.
  final void Function(ViewEffectNode node) onDestroy;

  @override
  final Zone zone = Zone.current;

  bool _destroyed = false;

  /// Whether [destroy] was called.
  bool get destroyed => _destroyed;

  @override
  void run() {
    if (isInNotificationPhase()) {
      throw StateError(
        'Schedulers cannot synchronously execute watches while scheduling.',
      );
    }
    runEffect(this);
  }

  @override
  void consumerMarkedDirty() => onDirty(this);

  @override
  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    consumerDestroy(this);

    final destroyFns = onDestroyFns;
    if (destroyFns != null) {
      onDestroyFns = null;
      for (final f in destroyFns) {
        f();
      }
    }

    cleanup();
    onDestroy(this);
  }

  @override
  String toString() => '[ViewEffect${debugName != null ? ' ($debugName)' : ''}]';
}

/// What the debug APIs use of the node of an effect.
abstract interface class EffectNodeDebug {
  /// The function passed to [effect].
  Object get userFn;

  /// Calls [fn] when the effect is destroyed.
  void addDestroyFn(void Function() fn);
}

/// The cleanup bookkeeping shared by root and view effects (Angular's
/// `EFFECT_NODE.cleanup` / `createEffectFn`).
mixin _EffectCleanups on BaseEffectNode implements EffectNodeDebug {
  @override
  void Function(EffectCleanupRegisterFn onCleanup) get userFn;
  List<EffectCleanupFn>? cleanupFns;
  List<void Function()>? onDestroyFns;

  @override
  void addDestroyFn(void Function() fn) => (onDestroyFns ??= <void Function()>[]).add(fn);

  late final EffectCleanupRegisterFn _onCleanup = _registerCleanup;

  void _registerCleanup(EffectCleanupFn cleanupFn) {
    (cleanupFns ??= <EffectCleanupFn>[]).add(cleanupFn);
  }

  @override
  void fn() => userFn(_onCleanup);

  @override
  void cleanup() {
    final fns = cleanupFns;
    if (fns == null || fns.isEmpty) return;
    final prevConsumer = setActiveConsumer(null);
    try {
      // Regardless of failure or success, cleanup is considered "completed"
      // and the list is cleared for the next run. An error from a cleanup
      // function still crashes the current run of the effect.
      while (fns.isNotEmpty) {
        fns.removeLast()();
      }
    } finally {
      cleanupFns = null;
      setActiveConsumer(prevConsumer);
    }
  }
}

final class _RootEffectNode extends BaseEffectNode with _EffectCleanups implements EffectRef, SchedulableEffect {
  _RootEffectNode(this.userFn, this.scheduler);

  @override
  final void Function(EffectCleanupRegisterFn onCleanup) userFn;
  final EffectScheduler scheduler;

  @override
  final Zone zone = Zone.current;

  @override
  void run() {
    if (isInNotificationPhase()) {
      throw StateError(
        'Schedulers cannot synchronously execute watches while scheduling.',
      );
    }
    runEffect(this);
  }

  @override
  void consumerMarkedDirty() {
    scheduler.schedule(this);
  }

  @override
  void destroy() {
    consumerDestroy(this);

    final destroyFns = onDestroyFns;
    if (destroyFns != null) {
      onDestroyFns = null;
      for (final f in destroyFns) {
        f();
      }
    }

    cleanup();
    scheduler.remove(this);
  }

  @override
  String toString() =>
      '[Effect${debugName != null ? ' ($debugName)' : ''}]';
}
