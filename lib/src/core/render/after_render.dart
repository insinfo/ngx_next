// Port of angular/packages/core/src/render3/after_render/{api,hooks,manager,
// view}.ts and render3/reactivity/after_render_effect.ts.
//
// Angular's phase specs (`{earlyRead, write, mixedReadWrite, read}`) pass the
// result of each phase to the next one with conditional types. Dart has none,
// so the specs are built by chaining the phases ([RenderPhases],
// [RenderEffectPhases]): each step knows the type of the previous result, and
// phases can only be added in their execution order.
import '../application_ref.dart' show PLATFORM_ID, isPlatformServer;
import '../debug/injector_profiler.dart' as di_profiler;
import '../debug/profiler.dart' show ProfilerEvent, profiler, profilerEnabled;
import '../di/injector.dart';
import '../signals/signals.dart';
import '../signals/primitives/graph.dart';
import '../tracing.dart';
import '../view/change_detection_scheduler.dart';
import '../view/view.dart' show ErrorHandler, View, ngDevModeEnabled, viewOfInjector;
import '../zone/ng_zone.dart';

/// The phase to run an after-render callback in (Angular's
/// `AfterRenderPhase`). Callbacks of the same phase run in registration
/// order; phases run in the order below after each render.
enum AfterRenderPhase {
  /// Reading from the DOM before a subsequent [write], for example to
  /// perform custom layout that the browser does not natively support.
  /// Never write to the DOM in this phase.
  earlyRead,

  /// Writing to the DOM. Never read from the DOM in this phase.
  write,

  /// Combined reads and writes. Avoid it when the work can be divided among
  /// the other phases: it can cause layout thrashing.
  mixedReadWrite,

  /// Reading from the DOM. Never write to the DOM in this phase.
  read,
}

/// A callback that runs after render (Angular's `AfterRenderRef`).
abstract interface class AfterRenderRef {
  /// Shuts down the callback, preventing it from being called again.
  void destroy();
}

final class _NoopAfterRenderRef implements AfterRenderRef {
  const _NoopAfterRenderRef();
  @override
  void destroy() {}
}

// ---------------------------------------------------------------------------
// Phase specs of afterNextRender / afterEveryRender
// ---------------------------------------------------------------------------

typedef _Hook = Object? Function(Object? previous);

/// After-render callbacks for several phases, for `afterNextRender.phases`
/// and `afterEveryRender.phases`. Each phase receives the result of the
/// closest previous one:
///
/// ```dart
/// afterNextRenderPhases(RenderPhases.earlyRead(() => box.offsetHeight)
///     .write((height) => other.style.height = '${height}px'));
/// ```
class RenderPhases {
  RenderPhases._(this._hooks);

  /// By [AfterRenderPhase.index].
  final List<_Hook?> _hooks;

  List<_Hook?> _with(AfterRenderPhase phase, _Hook hook) => List<_Hook?>.of(_hooks)..[phase.index] = hook;

  /// Starts with [AfterRenderPhase.earlyRead].
  static RenderPhasesAfterEarlyRead<E> earlyRead<E>(E Function() callback) =>
      RenderPhasesAfterEarlyRead<E>._([(_) => callback(), null, null, null]);

  /// Starts with [AfterRenderPhase.write].
  static RenderPhasesAfterWrite<W> write<W>(W Function() callback) =>
      RenderPhasesAfterWrite<W>._([null, (_) => callback(), null, null]);

  /// Starts with [AfterRenderPhase.mixedReadWrite].
  static RenderPhasesAfterMixedReadWrite<M> mixedReadWrite<M>(M Function() callback) =>
      RenderPhasesAfterMixedReadWrite<M>._([null, null, (_) => callback(), null]);

  /// Only [AfterRenderPhase.read].
  static RenderPhases read(void Function() callback) => RenderPhases._([null, null, null, (_) => _call(callback)]);
}

Object? _call(void Function() callback) {
  callback();
  return null;
}

/// [RenderPhases] whose last phase so far returns a [T]; only the read phase
/// can follow.
class RenderPhasesAfterMixedReadWrite<T> extends RenderPhases {
  RenderPhasesAfterMixedReadWrite._(super.hooks) : super._();

  /// Adds the [AfterRenderPhase.read] callback.
  RenderPhases read(void Function(T previous) callback) => RenderPhases._(_with(AfterRenderPhase.read, (previous) {
        callback(previous as T);
        return null;
      }));
}

/// [RenderPhases] whose last phase so far returns a [T]; the mixed read/write
/// phase or a later one can follow.
class RenderPhasesAfterWrite<T> extends RenderPhasesAfterMixedReadWrite<T> {
  RenderPhasesAfterWrite._(super.hooks) : super._();

  /// Adds the [AfterRenderPhase.mixedReadWrite] callback.
  RenderPhasesAfterMixedReadWrite<M> mixedReadWrite<M>(M Function(T previous) callback) =>
      RenderPhasesAfterMixedReadWrite<M>._(
          _with(AfterRenderPhase.mixedReadWrite, (previous) => callback(previous as T)));
}

/// [RenderPhases] whose last phase so far returns a [T]; the write phase or a
/// later one can follow.
class RenderPhasesAfterEarlyRead<T> extends RenderPhasesAfterWrite<T> {
  RenderPhasesAfterEarlyRead._(super.hooks) : super._();

  /// Adds the [AfterRenderPhase.write] callback.
  RenderPhasesAfterWrite<W> write<W>(W Function(T previous) callback) =>
      RenderPhasesAfterWrite<W>._(_with(AfterRenderPhase.write, (previous) => callback(previous as T)));
}

// ---------------------------------------------------------------------------
// afterNextRender / afterEveryRender
// ---------------------------------------------------------------------------

List<_Hook?> _singleHook(AfterRenderPhase phase, void Function() callback) =>
    List<_Hook?>.filled(4, null)..[phase.index] = (_) => _call(callback);

/// Registers [callback] to run the next time the application has finished
/// rendering, in [phase] (Angular's `afterNextRender`).
///
/// It runs outside the Angular zone and never on the server. It must be
/// called in an injection context, or with an [injector]. Registered in a
/// component or directive, it runs once the view was rendered. Unless
/// [manualCleanup], it is dropped when the current `DestroyRef` is destroyed.
AfterRenderRef afterNextRender(void Function() callback,
        {AfterRenderPhase phase = AfterRenderPhase.mixedReadWrite, Injector? injector, bool manualCleanup = false}) =>
    _register('afterNextRender', _singleHook(phase, callback), injector, manualCleanup, once: true);

/// [afterNextRender] with callbacks for several phases.
AfterRenderRef afterNextRenderPhases(RenderPhases phases, {Injector? injector, bool manualCleanup = false}) =>
    _register('afterNextRender', phases._hooks, injector, manualCleanup, once: true);

/// Registers [callback] to run each time the application finishes rendering,
/// in [phase] (Angular's `afterEveryRender`). See [afterNextRender].
AfterRenderRef afterEveryRender(void Function() callback,
    {AfterRenderPhase phase = AfterRenderPhase.mixedReadWrite, Injector? injector, bool manualCleanup = false}) {
  _assertEveryRenderNotReactive();
  return _register('afterEveryRender', _singleHook(phase, callback), injector, manualCleanup, once: false);
}

/// [afterEveryRender] with callbacks for several phases.
AfterRenderRef afterEveryRenderPhases(RenderPhases phases, {Injector? injector, bool manualCleanup = false}) {
  _assertEveryRenderNotReactive();
  return _register('afterEveryRender', phases._hooks, injector, manualCleanup, once: false);
}

void _assertEveryRenderNotReactive() {
  if (!ngDevModeEnabled) return;
  assertNotInReactiveContext(
      'afterEveryRender',
      'Call `afterEveryRender` outside of a reactive context. For example, schedule the render '
          'callback inside the component constructor`.');
}

Injector _requireInjector(String fn) {
  final i = getCurrentInjector();
  if (i == null) {
    throw StateError('NG0203: $fn() can only be used within an injection context.');
  }
  return i;
}

bool _isServer(Injector injector) {
  final platform = injector.get<String?>(PLATFORM_ID, optional: true);
  return platform != null && isPlatformServer(platform);
}

AfterRenderRef _register(String name, List<_Hook?> hooks, Injector? injectorOption, bool manualCleanup,
    {required bool once}) {
  final injector = injectorOption ?? _requireInjector(name);
  if (_isServer(injector)) return const _NoopAfterRenderRef();
  final impl = injector.get<AfterRenderImpl>(AfterRenderImpl);
  final sequence = AfterRenderSequence(
    impl,
    hooks,
    viewOfInjector(injector),
    once,
    manualCleanup ? null : injector.get<DestroyRef>(DestroyRef),
    injector.get<TracingService?>(TRACING_SERVICE, optional: true)?.snapshot(null),
  );
  impl.register(sequence);
  return sequence;
}

// ---------------------------------------------------------------------------
// Manager
// ---------------------------------------------------------------------------

/// Runs the after-render sequences of an application (Angular's
/// `AfterRenderImpl`), from `ApplicationRef.tick`.
class AfterRenderImpl {
  AfterRenderImpl(this._ngZone, this._scheduler, this._errorHandler);

  final NgZone _ngZone;
  final ChangeDetectionScheduler _scheduler;
  final ErrorHandler _errorHandler;

  /// Current set of active sequences.
  final Set<AfterRenderSequence> _sequences = {};

  /// Sequences registered while the current ones run, added once they ran.
  final Set<AfterRenderSequence> _deferredRegistrations = {};

  /// Whether the sequences are running.
  bool executing = false;

  /// Runs the sequences phase by phase. [_sequences] does not change
  /// meanwhile: registrations and removals are deferred.
  void execute() {
    if (_sequences.isEmpty) return;
    final profiling = ngDevModeEnabled && profilerEnabled;
    if (profiling) profiler(ProfilerEvent.afterRenderHooksStart);

    executing = true;
    try {
      for (var phase = 0; phase < 4; phase++) {
        for (final sequence in _sequences) {
          final hook = sequence.hooks[phase];
          if (hook == null || sequence.erroredOrDestroyed) continue;
          try {
            sequence.pipelinedValue = _ngZone.runOutsideAngular(() {
              final snapshot = sequence.snapshot;
              return snapshot == null
                  ? hook(sequence.pipelinedValue)
                  : snapshot.run(TracingAction.afterNextRender, () => hook(sequence.pipelinedValue));
            });
          } catch (e, st) {
            sequence.erroredOrDestroyed = true;
            _errorHandler.handleError(e, st);
          }
        }
      }
    } finally {
      executing = false;
    }

    // Reset the state of the sequences and collect the one-shot ones.
    List<AfterRenderSequence>? done;
    for (final sequence in _sequences) {
      sequence.afterRun();
      if (sequence.once) (done ??= []).add(sequence);
    }
    if (done != null) {
      for (final sequence in done) {
        _sequences.remove(sequence);
        // Releases the DestroyRef callback now rather than when the
        // injector is destroyed.
        sequence.destroy();
      }
    }

    if (_deferredRegistrations.isNotEmpty) {
      _sequences.addAll(_deferredRegistrations);
      _deferredRegistrations.clear();
      _scheduler.notify(NotificationSource.renderHook);
    }
    if (profiling) profiler(ProfilerEvent.afterRenderHooksEnd);
  }

  void register(AfterRenderSequence sequence) {
    final view = sequence.view;
    if (view != null) {
      // Added to the manager once the view was refreshed.
      view.scheduleAfterRenderSequence(sequence);
    } else {
      addSequence(sequence);
    }
  }

  void addSequence(AfterRenderSequence sequence) {
    // Registrations made while hooks are running are deferred: the sequence
    // could otherwise start in the current pass with its earlier phases
    // already skipped.
    (executing ? _deferredRegistrations : _sequences).add(sequence);
    _scheduler.notify(NotificationSource.renderHook);
  }

  void unregister(AfterRenderSequence sequence) {
    if (executing && _sequences.contains(sequence)) {
      // The set is being iterated: do not run it any more, and remove it at
      // the end of the current execution.
      sequence
        ..erroredOrDestroyed = true
        ..pipelinedValue = null
        ..once = true;
    } else {
      _sequences.remove(sequence);
      _deferredRegistrations.remove(sequence);
    }
  }
}

/// The callbacks of one registration (Angular's `AfterRenderSequence`).
class AfterRenderSequence implements AfterRenderRef {
  AfterRenderSequence(this.impl, this.hooks, this.view, this.once, DestroyRef? destroyRef, [this.snapshot]) {
    _unregisterOnDestroy = destroyRef?.onDestroy(destroy);
  }

  final AfterRenderImpl impl;

  /// By [AfterRenderPhase.index].
  final List<Object? Function(Object? previous)?> hooks;

  /// The view whose rendering the sequence waits for, if any.
  final View? view;
  bool once;
  TracingSnapshot? snapshot;

  /// Whether this sequence errored or was destroyed during this execution:
  /// its remaining hooks are skipped.
  bool erroredOrDestroyed = false;

  /// The value returned by the last hook that ran, if any.
  Object? pipelinedValue;

  void Function()? _unregisterOnDestroy;

  /// Called once when the sequence is destroyed.
  List<void Function()>? onDestroyFns;

  void afterRun() {
    erroredOrDestroyed = false;
    pipelinedValue = null;
    // The snapshot only associates the first run with the context that
    // created the sequence.
    snapshot?.dispose();
    snapshot = null;
  }

  @override
  void destroy() {
    impl.unregister(this);
    final unregister = _unregisterOnDestroy;
    _unregisterOnDestroy = null;
    unregister?.call();
    view?.unscheduleAfterRenderSequence(this);
    final destroyFns = onDestroyFns;
    if (destroyFns == null) return;
    onDestroyFns = null;
    for (final fn in destroyFns) {
      fn();
    }
  }
}

// ---------------------------------------------------------------------------
// afterRenderEffect
// ---------------------------------------------------------------------------

typedef _EffectHook = Object? Function(Object? previous, EffectCleanupRegisterFn onCleanup);

/// Creates the node of a phase with the static type of its value, so that the
/// next phase receives a `Signal` of that type.
typedef _NodeFactory = _PhaseNode<Object?> Function(_AfterRenderEffectSequence sequence, AfterRenderPhase phase);

/// [userFn] is the function [hook] calls, for debugging.
_NodeFactory _nodeFactory<T>(Object userFn, _EffectHook hook) =>
    (sequence, phase) => _PhaseNode<T>(sequence, phase, hook, userFn);

/// After-render effects for several phases, for [afterRenderEffectPhases].
/// Each phase receives the result of the closest previous one as a [Signal],
/// and only reruns when a signal it read changed:
///
/// ```dart
/// afterRenderEffectPhases(RenderEffectPhases.earlyRead((_) => measure(width()))
///     .write((size, onCleanup) => apply(size())));
/// ```
class RenderEffectPhases {
  RenderEffectPhases._(this._factories);

  /// By [AfterRenderPhase.index].
  final List<_NodeFactory?> _factories;

  List<_NodeFactory?> _with(AfterRenderPhase phase, _NodeFactory factory) =>
      List<_NodeFactory?>.of(_factories)..[phase.index] = factory;

  /// Starts with [AfterRenderPhase.earlyRead].
  static RenderEffectPhasesAfterEarlyRead<E> earlyRead<E>(E Function(EffectCleanupRegisterFn onCleanup) callback) =>
      RenderEffectPhasesAfterEarlyRead<E>._([_nodeFactory<E>(callback, (_, c) => callback(c)), null, null, null]);

  /// Starts with [AfterRenderPhase.write].
  static RenderEffectPhasesAfterWrite<W> write<W>(W Function(EffectCleanupRegisterFn onCleanup) callback) =>
      RenderEffectPhasesAfterWrite<W>._([null, _nodeFactory<W>(callback, (_, c) => callback(c)), null, null]);

  /// Starts with [AfterRenderPhase.mixedReadWrite].
  static RenderEffectPhasesAfterMixedReadWrite<M> mixedReadWrite<M>(
          M Function(EffectCleanupRegisterFn onCleanup) callback) =>
      RenderEffectPhasesAfterMixedReadWrite<M>._([null, null, _nodeFactory<M>(callback, (_, c) => callback(c)), null]);

  /// Only [AfterRenderPhase.read].
  static RenderEffectPhases read(void Function(EffectCleanupRegisterFn onCleanup) callback) =>
      RenderEffectPhases._([null, null, null, _nodeFactory<void>(callback, (_, c) => _callWith(callback, c))]);
}

Object? _callWith(void Function(EffectCleanupRegisterFn) callback, EffectCleanupRegisterFn onCleanup) {
  callback(onCleanup);
  return null;
}

/// [RenderEffectPhases] whose last phase so far returns a [T]; only the read
/// phase can follow.
class RenderEffectPhasesAfterMixedReadWrite<T> extends RenderEffectPhases {
  RenderEffectPhasesAfterMixedReadWrite._(super.factories) : super._();

  /// Adds the [AfterRenderPhase.read] effect.
  RenderEffectPhases read(void Function(Signal<T> previous, EffectCleanupRegisterFn onCleanup) callback) =>
      RenderEffectPhases._(_with(
          AfterRenderPhase.read,
          _nodeFactory<void>(callback, (previous, onCleanup) {
            callback(previous! as Signal<T>, onCleanup);
            return null;
          })));
}

/// [RenderEffectPhases] whose last phase so far returns a [T]; the mixed
/// read/write phase or a later one can follow.
class RenderEffectPhasesAfterWrite<T> extends RenderEffectPhasesAfterMixedReadWrite<T> {
  RenderEffectPhasesAfterWrite._(super.factories) : super._();

  /// Adds the [AfterRenderPhase.mixedReadWrite] effect.
  RenderEffectPhasesAfterMixedReadWrite<M> mixedReadWrite<M>(
          M Function(Signal<T> previous, EffectCleanupRegisterFn onCleanup) callback) =>
      RenderEffectPhasesAfterMixedReadWrite<M>._(_with(
          AfterRenderPhase.mixedReadWrite, _nodeFactory<M>(callback, (previous, c) => callback(previous! as Signal<T>, c))));
}

/// [RenderEffectPhases] whose last phase so far returns a [T]; the write
/// phase or a later one can follow.
class RenderEffectPhasesAfterEarlyRead<T> extends RenderEffectPhasesAfterWrite<T> {
  RenderEffectPhasesAfterEarlyRead._(super.factories) : super._();

  /// Adds the [AfterRenderPhase.write] effect.
  RenderEffectPhasesAfterWrite<W> write<W>(
          W Function(Signal<T> previous, EffectCleanupRegisterFn onCleanup) callback) =>
      RenderEffectPhasesAfterWrite<W>._(
          _with(AfterRenderPhase.write, _nodeFactory<W>(callback, (previous, c) => callback(previous! as Signal<T>, c))));
}

/// Registers an effect that runs in [phase] when the application finishes
/// rendering and a signal it read changed (Angular's `afterRenderEffect`).
///
/// Use it to synchronize the DOM with signals: unlike [afterEveryRender] it
/// does not run after every render, and unlike `effect` it sees the rendered
/// DOM. It never runs on the server. See [afterRenderEffectPhases] for
/// several phases.
AfterRenderRef afterRenderEffect(void Function(EffectCleanupRegisterFn onCleanup) callback,
    {AfterRenderPhase phase = AfterRenderPhase.mixedReadWrite,
    Injector? injector,
    bool manualCleanup = false,
    String? debugName}) {
  final factories = List<_NodeFactory?>.filled(4, null);
  factories[phase.index] = _nodeFactory<void>(callback, (_, onCleanup) => _callWith(callback, onCleanup));
  return _registerEffect(factories, injector, manualCleanup, debugName);
}

/// [afterRenderEffect] with effects for several phases.
AfterRenderRef afterRenderEffectPhases(RenderEffectPhases phases,
        {Injector? injector, bool manualCleanup = false, String? debugName}) =>
    _registerEffect(phases._factories, injector, manualCleanup, debugName);

AfterRenderRef _registerEffect(
    List<_NodeFactory?> factories, Injector? injectorOption, bool manualCleanup, String? debugName) {
  if (ngDevModeEnabled) {
    assertNotInReactiveContext(
        'afterRenderEffect',
        'Call `afterRenderEffect` outside of a reactive context. For example, create the render '
            'effect inside the component constructor`.');
  }
  final injector = injectorOption ?? _requireInjector('afterRenderEffect');
  if (_isServer(injector)) return const _NoopAfterRenderRef();
  final impl = injector.get<AfterRenderImpl>(AfterRenderImpl);
  final sequence = _AfterRenderEffectSequence(
    impl,
    factories,
    viewOfInjector(injector),
    injector.get<ChangeDetectionScheduler>(ChangeDetectionScheduler),
    injector,
    manualCleanup ? null : injector.get<DestroyRef>(DestroyRef),
    injector.get<TracingService?>(TRACING_SERVICE, optional: true)?.snapshot(null),
    debugName,
  );
  impl.register(sequence);
  return sequence;
}

/// Angular's `AfterRenderEffectSequence`: a sequence whose hooks are
/// reactive nodes.
final class _AfterRenderEffectSequence extends AfterRenderSequence implements AfterRenderEffectDebug {
  _AfterRenderEffectSequence(AfterRenderImpl impl, List<_NodeFactory?> factories, View? view, this.scheduler,
      Injector injector, DestroyRef? destroyRef, TracingSnapshot? snapshot, String? debugName)
      : super(impl, List<_Hook?>.filled(4, null), view, false, destroyRef, snapshot) {
    for (final phase in AfterRenderPhase.values) {
      final factory = factories[phase.index];
      if (factory == null) continue;
      final node = nodes[phase.index] = factory(this, phase);
      hooks[phase.index] = node.phaseFn;
      if (ngDevModeEnabled) {
        final name = phase.name;
        node.debugName = '${debugName ?? 'afterRenderEffect'} - ${name[0].toUpperCase()}${name.substring(1)} phase';
        if (di_profiler.injectorProfilerEnabled) {
          di_profiler.runInInjectorProfilerContext<void>(
              injector, null, () => di_profiler.emitAfterRenderEffectPhaseCreatedEvent(node));
        }
      }
      runPostProducerCreatedFn(node);
    }
  }

  final ChangeDetectionScheduler scheduler;

  /// While running, the last phase that ran (an [AfterRenderPhase.index]),
  /// otherwise -1.
  int lastPhase = -1;

  @override
  final List<_PhaseNode<Object?>?> nodes = List<_PhaseNode<Object?>?>.filled(4, null);

  @override
  void afterRun() {
    super.afterRun();
    lastPhase = -1;
  }

  @override
  void destroy() {
    super.destroy();
    for (final node in nodes) {
      if (node == null) continue;
      try {
        node.runCleanups();
      } finally {
        consumerDestroy(node);
      }
    }
  }
}

/// The reactive nodes of an [afterRenderEffect] (tests and debugging).
abstract interface class AfterRenderEffectDebug {
  /// By [AfterRenderPhase.index].
  List<ReactiveNode?> get nodes;
}

/// The effect of one phase, and the [Signal] of its result for the next
/// phase (Angular's `AFTER_RENDER_PHASE_EFFECT_NODE`).
final class _PhaseNode<T> extends ReactiveNode implements Signal<T>, EffectNodeDebug {
  _PhaseNode(this.sequence, this.phase, this.hook, this.userFn) : super(consumerIsAlwaysLive: true) {
    consumerAllowSignalWrites = true;
    dirty = true;
  }

  final _AfterRenderEffectSequence sequence;
  final AfterRenderPhase phase;
  final _EffectHook hook;

  @override
  final Object userFn;

  @override
  void addDestroyFn(void Function() fn) => (sequence.onDestroyFns ??= []).add(fn);

  bool _hasValue = false;
  T? _value;
  List<EffectCleanupFn>? _cleanup;

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.afterRenderEffectPhase;

  @override
  T call() {
    producerAccessed(this);
    return _value as T;
  }

  void _registerCleanup(EffectCleanupFn fn) => (_cleanup ??= []).add(fn);

  void runCleanups() {
    final fns = _cleanup;
    if (fns == null) return;
    // Cleared even when a cleanup function throws.
    _cleanup = null;
    for (final fn in fns) {
      fn();
    }
  }

  @override
  void consumerMarkedDirty() {
    if (sequence.impl.executing) {
      // Not reached yet in the current execution: it will be.
      if (sequence.lastPhase == -1 || sequence.lastPhase < phase.index) return;
      // A later phase dirtied an earlier one: no further phase runs until
      // the earlier one reruns.
      sequence.erroredOrDestroyed = true;
    }
    sequence.scheduler.notify(NotificationSource.renderHook);
  }

  Object? phaseFn(Object? previousValue) {
    sequence.lastPhase = phase.index;
    if (!dirty) return this;
    dirty = false;
    // Nothing read by the last run changed.
    if (_hasValue && !consumerPollProducersForChange(this)) return this;

    runCleanups();
    final prevConsumer = consumerBeforeComputation(this);
    final T newValue;
    try {
      newValue = hook(previousValue, _registerCleanup) as T;
    } finally {
      consumerAfterComputation(this, prevConsumer);
    }
    if (!_hasValue || !defaultEquals(_value, newValue)) {
      _hasValue = true;
      _value = newValue;
      version++;
    }
    return this;
  }
}
