// Runtime of `@defer` blocks. Ports angular/packages/core/src/defer:
// interfaces.ts (states, TDeferBlockDetails / LDeferBlockDetails),
// rendering.ts (state transitions with `minimum` / `after` timing),
// triggering.ts (dependency loading, triggering), instructions.ts (the
// `ɵɵdefer*` instructions), dom_triggers.ts (trigger element polling) and
// cleanup.ts.
//
// A `@defer` block compiles to a [DeferBlock] container (Angular's LContainer
// plus its LDeferBlockDetails) sharing one [DeferBlockDetails] per template
// declaration (Angular's TDeferBlockDetails): the dependency loading state is
// shared by every instance of the block, e.g. inside a `@for`.
//
// Incremental hydration: a block rendered by the server with `hydrate`
// triggers keeps its server-rendered content in the browser (no regular
// trigger, no placeholder) until a `hydrate` trigger fires; it is then
// hydrated through `triggerHydrationFromBlockName` (hydration/incremental.dart).
import 'dart:async';

import '../../common/errors.dart' show RuntimeError;
import '../clock.dart' show clockNowMillis;
import '../application_ref.dart' show PLATFORM_ID, isPlatformServer;
import '../render/after_render.dart' show AfterRenderPhase, AfterRenderRef, afterEveryRender;
import '../debug/profiler.dart' show ProfilerEvent, profiler, profilerEnabled;
import '../di/injector.dart';
import '../hydration/incremental.dart' show triggerHydrationFromBlockName;
import '../hydration/interfaces.dart' show DeferBlockTrigger, HydrateTriggerDetails;
import '../hydration/tokens.dart' show IS_INCREMENTAL_HYDRATION_ENABLED;
import '../signals/primitives/graph.dart' show setActiveConsumer;
import '../view/change_detection_scheduler.dart' show ChangeDetectionScheduler, NotificationSource, PendingTasksInternal;
import '../view/js_semantics.dart' show truthy;
import '../view/view.dart';
import '../zone/ng_zone.dart' show NgZone;
import 'application_triggers.dart';
import 'registry.dart';
import 'triggers.dart';

/// The state of a `@defer` block (Angular's `DeferBlockState`): the index is
/// the state's order, a block only moves to a later state.
enum DeferBlockState {
  /// The placeholder block content is rendered.
  placeholder,

  /// The loading block content is rendered.
  loading,

  /// The main content block content is rendered.
  complete,

  /// The error block content is rendered.
  error,
}

/// How `@defer` blocks behave in tests (Angular's `DeferBlockBehavior`).
enum DeferBlockBehavior {
  /// Triggers never fire; tests render states with the testing API.
  manual,

  /// Triggers fire as in the application (the default).
  playthrough,
}

/// Configuration of `@defer` blocks, provided with [DEFER_BLOCK_CONFIG]
/// (Angular's `DeferBlockConfig`).
class DeferBlockConfig {
  const DeferBlockConfig({this.behavior = DeferBlockBehavior.playthrough});
  final DeferBlockBehavior behavior;
}

/// **Internal**: configures `@defer` block behavior (used by testing).
// ignore: constant_identifier_names
const InjectionToken<DeferBlockConfig> DEFER_BLOCK_CONFIG = InjectionToken<DeferBlockConfig>('DEFER_BLOCK_CONFIG');

/// Loads the dependencies of a `@defer` block (Angular's
/// `DependencyResolverFn`): futures (deferred library loads) and values.
typedef DependencyResolverFn = List<FutureOr<Object?>> Function();

/// Replaces the dependency loading function of `@defer` blocks (Angular's
/// `DeferBlockDependencyInterceptor`); consulted in dev mode only.
abstract class DeferBlockDependencyInterceptor {
  DependencyResolverFn? intercept(DependencyResolverFn? dependencyFn);
  void setInterceptor(DependencyResolverFn? Function(DependencyResolverFn?) interceptorFn);
}

/// **Internal**: provides a [DeferBlockDependencyInterceptor].
// ignore: constant_identifier_names
const InjectionToken<DeferBlockDependencyInterceptor> DEFER_BLOCK_DEPENDENCY_INTERCEPTOR =
    InjectionToken<DeferBlockDependencyInterceptor>('DEFER_BLOCK_DEPENDENCY_INTERCEPTOR');

/// Loading state of the dependencies of a `@defer` block.
enum DeferDependenciesLoadingState { notStarted, inProgress, complete, failed }

/// Kinds of trigger (Angular's `TriggerType`).
enum DeferTriggerType { regular, prefetch, hydrate }

/// Static information about a `@defer` block, shared by its instances
/// (Angular's `TDeferBlockDetails`). Generated code declares one per block.
class DeferBlockDetails {
  DeferBlockDetails({
    this.dependencyResolverFn,
    this.hasPlaceholder = false,
    this.hasLoading = false,
    this.hasError = false,
    this.placeholderMinimumTime,
    this.loadingMinimumTime,
    this.loadingAfterTime,
    this.hasHydrateTriggers = false,
    this.componentName,
  });

  /// Loads the block's dependencies, or null when they are loaded eagerly.
  final DependencyResolverFn? dependencyResolverFn;

  final bool hasPlaceholder;
  final bool hasLoading;
  final bool hasError;

  /// `@placeholder (minimum ...)`, in milliseconds.
  final int? placeholderMinimumTime;

  /// `@loading (minimum ...)`, in milliseconds.
  final int? loadingMinimumTime;

  /// `@loading (after ...)`, in milliseconds.
  final int? loadingAfterTime;

  /// Whether the block has `hydrate` triggers.
  final bool hasHydrateTriggers;

  /// The block's `hydrate` triggers, registered by the hydrate instructions
  /// (Angular's `TDeferBlockDetails.hydrateTriggers`).
  Map<int, HydrateTriggerDetails?>? hydrateTriggers;

  /// The component whose template declares the block (error messages).
  final String? componentName;

  /// Whether `minimum` / `after` timing applies (Angular enables
  /// `applyDeferBlockStateWithScheduling` for such blocks).
  bool get usesTimerScheduling => loadingAfterTime != null || loadingMinimumTime != null || placeholderMinimumTime != null;

  DeferDependenciesLoadingState loadingState = DeferDependenciesLoadingState.notStarted;

  /// Pending dependency loading, awaited by every instance of the block.
  Future<void>? loadingFuture;

  /// Text of the block's triggers (dev mode, for tooling).
  Set<String>? debugTriggers;

  void _trackTrigger(String text) {
    if (ngDevModeEnabled) (debugTriggers ??= <String>{}).add(text);
  }
}

final Object _unset = Object();

/// An instance of a `@defer` block: a container showing the view of the
/// current [state] (Angular's defer LContainer and `LDeferBlockDetails`).
///
/// Generated code creates it with the block's [details] and a factory
/// returning the view of a state (null when the block has no such
/// sub-block), then calls the trigger instructions: [onIdle], [onTimer],
/// [onImmediate], [onHover], [onInteraction], [onViewport] and their
/// `prefetch` variants in the creation pass, [when] / [prefetchWhen] in the
/// update pass.
class DeferBlock extends ViewContainer {
  DeferBlock(super.hostView, super.anchor, this.details, this._factory) {
    // The server-rendered state of the block (Angular's `SSR_UNIQUE_ID` and
    // `SSR_BLOCK_STATE`, read from the dehydrated views of the container).
    final dehydrated = hostView.renderer.hydration?.dehydratedViews(this);
    if (dehydrated != null && dehydrated.isNotEmpty) {
      ssrUniqueId = dehydrated.first.deferBlockId;
      ssrBlockState = dehydrated.first.deferBlockState;
    }
    DehydratedBlockRegistry? registry;
    final id = ssrUniqueId;
    if (id != null && _isIncrementalHydrationEnabled) {
      // Hydration runtime code reaches the block through the registry.
      registry = _injector.get<DehydratedBlockRegistry>(DEHYDRATED_BLOCK_REGISTRY);
      registry.add(id, this);
    }
    // Port of the `onLViewDestroy` hook of `ɵɵdefer`.
    void onHostDestroy() {
      _invokeAllTriggerCleanupFns();
      if (id != null) registry?.cleanup([id]);
    }

    // The hook is not needed once the block is triggered, unless the block
    // is in the registry.
    final removeDestroyHook = hostView.onDestroy(onHostDestroy);
    if (registry == null) _storeTriggerCleanupFn(DeferTriggerType.regular, removeDestroyHook);
  }

  final DeferBlockDetails details;
  final View? Function(DeferBlockState state) _factory;

  int _state = -1;
  DeferBlockState? _nextState;
  int? _stateIsFrozenUntil;
  void Function()? _loadingAfterCleanupFn;
  List<void Function()>? _triggerCleanupFns;
  List<void Function()>? _prefetchTriggerCleanupFns;
  List<void Function()>? _hydrateTriggerCleanupFns;
  List<void Function()>? _onCompleteFns;
  Object? _whenValue = _unset;
  Object? _prefetchWhenValue = _unset;
  Object? _hydrateWhenValue = _unset;

  /// The id of the block in the server's hydration data, when the server
  /// rendered it with incremental hydration (Angular's `SSR_UNIQUE_ID`).
  String? ssrUniqueId;

  /// The state the server rendered (Angular's `SSR_BLOCK_STATE`): the block
  /// does not render an earlier state.
  int? ssrBlockState;

  /// Index of the [DeferBlockState] of the block, or -1 (debug utilities).
  int get debugState => _state;

  /// Whether the block rendered its `@error` block.
  bool get hasErrored => _state == DeferBlockState.error.index;

  /// The state rendered, null before the first one.
  DeferBlockState? get state => _state < 0 ? null : DeferBlockState.values[_state];

  /// The rendered placeholder view, if the block shows its placeholder (the
  /// trigger elements of `on hover` etc. with no target live in it).
  View? get placeholderView =>
      _state == DeferBlockState.placeholder.index && views.isNotEmpty ? views.first : null;

  Injector get _injector => hostView.injector;

  late final bool _isServer = isPlatformServer(_injector.get<String?>(PLATFORM_ID, optional: true) ?? 'browser');

  bool get _isIncrementalHydrationEnabled =>
      _injector.get<bool?>(IS_INCREMENTAL_HYDRATION_ENABLED, optional: true) ?? false;

  DeferTriggers get _triggers => deferTriggersOf(_injector);

  // ---------------------------------------------------------------------------
  // Instructions
  // ---------------------------------------------------------------------------

  /// `on idle` / `on idle(timeout)` (`ɵɵdeferOnIdle`).
  void onIdle([int? timeout]) {
    details._trackTrigger(timeout != null && timeout != 0 ? 'on idle($timeout)' : 'on idle');
    if (!_shouldAttachTrigger(DeferTriggerType.regular)) return;
    final triggers = _triggers;
    _scheduleDelayedTrigger((callback) => triggers.onIdle(callback, timeout: timeout));
  }

  /// `prefetch on idle` (`ɵɵdeferPrefetchOnIdle`).
  void prefetchOnIdle([int? timeout]) {
    details._trackTrigger(timeout != null && timeout != 0 ? 'prefetch on idle($timeout)' : 'prefetch on idle');
    if (!_shouldAttachTrigger(DeferTriggerType.prefetch)) return;
    final triggers = _triggers;
    _scheduleDelayedPrefetching((callback) => triggers.onIdle(callback, timeout: timeout));
  }

  /// `on immediate` (`ɵɵdeferOnImmediate`).
  void onImmediate() {
    details._trackTrigger('on immediate');
    if (!_shouldAttachTrigger(DeferTriggerType.regular)) return;
    if (!details.hasLoading) _renderPlaceholder();
    _triggerDeferBlock(DeferTriggerType.regular, sync: true);
  }

  /// `prefetch on immediate` (`ɵɵdeferPrefetchOnImmediate`).
  void prefetchOnImmediate() {
    details._trackTrigger('prefetch on immediate');
    if (!_shouldAttachTrigger(DeferTriggerType.prefetch)) return;
    if (details.loadingState == DeferDependenciesLoadingState.notStarted) _triggerResourceLoading();
  }

  /// `on timer(delay)` (`ɵɵdeferOnTimer`).
  void onTimer(int delay) {
    details._trackTrigger('on timer(${delay}ms)');
    if (!_shouldAttachTrigger(DeferTriggerType.regular)) return;
    final triggers = _triggers;
    _scheduleDelayedTrigger((callback) => triggers.onTimer(delay, callback));
  }

  /// `prefetch on timer(delay)` (`ɵɵdeferPrefetchOnTimer`).
  void prefetchOnTimer(int delay) {
    details._trackTrigger('prefetch on timer(${delay}ms)');
    if (!_shouldAttachTrigger(DeferTriggerType.prefetch)) return;
    final triggers = _triggers;
    _scheduleDelayedPrefetching((callback) => triggers.onTimer(delay, callback));
  }

  /// `on hover` / `on hover(target)` (`ɵɵdeferOnHover`). [target] returns
  /// the trigger element, or null while it is not rendered (a target in the
  /// placeholder, [inPlaceholder]).
  void onHover(Object? Function() target, {bool hasReference = true, bool inPlaceholder = false}) {
    details._trackTrigger('on hover${hasReference ? '(<target>)' : ''}');
    _onDomTrigger(target, inPlaceholder, (e, cb) => _triggers.onHover(e, cb, renderer));
  }

  /// `prefetch on hover` (`ɵɵdeferPrefetchOnHover`).
  void prefetchOnHover(Object? Function() target, {bool hasReference = true, bool inPlaceholder = false}) {
    details._trackTrigger('prefetch on hover${hasReference ? '(<target>)' : ''}');
    _prefetchOnDomTrigger(target, inPlaceholder, (e, cb) => _triggers.onHover(e, cb, renderer));
  }

  /// `on interaction` / `on interaction(target)` (`ɵɵdeferOnInteraction`).
  void onInteraction(Object? Function() target, {bool hasReference = true, bool inPlaceholder = false}) {
    details._trackTrigger('on interaction${hasReference ? '(<target>)' : ''}');
    _onDomTrigger(target, inPlaceholder, (e, cb) => _triggers.onInteraction(e, cb, renderer));
  }

  /// `prefetch on interaction` (`ɵɵdeferPrefetchOnInteraction`).
  void prefetchOnInteraction(Object? Function() target, {bool hasReference = true, bool inPlaceholder = false}) {
    details._trackTrigger('prefetch on interaction${hasReference ? '(<target>)' : ''}');
    _prefetchOnDomTrigger(target, inPlaceholder, (e, cb) => _triggers.onInteraction(e, cb, renderer));
  }

  /// `on viewport` / `on viewport(target)` / `on viewport({...})`
  /// (`ɵɵdeferOnViewport`).
  void onViewport(Object? Function() target,
      {bool hasReference = true, bool inPlaceholder = false, Map<String, Object?>? options}) {
    details._trackTrigger('on viewport${hasReference ? '(<target>)' : ''}');
    _onDomTrigger(target, inPlaceholder, (e, cb) => _triggers.onViewport(e, cb, options));
  }

  /// `prefetch on viewport` (`ɵɵdeferPrefetchOnViewport`).
  void prefetchOnViewport(Object? Function() target,
      {bool hasReference = true, bool inPlaceholder = false, Map<String, Object?>? options}) {
    details._trackTrigger('prefetch on viewport${hasReference ? '(<target>)' : ''}');
    _prefetchOnDomTrigger(target, inPlaceholder, (e, cb) => _triggers.onViewport(e, cb, options));
  }

  // ----- hydrate triggers (incremental hydration) -----

  Map<int, HydrateTriggerDetails?> get _hydrateTriggers => details.hydrateTriggers ??= {};

  /// `hydrate on idle` (`ɵɵdeferHydrateOnIdle`).
  void hydrateOnIdle([int? timeout]) {
    details._trackTrigger(timeout != null && timeout != 0 ? 'hydrate on idle($timeout)' : 'hydrate on idle');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    _hydrateTriggers[DeferBlockTrigger.idle] = null;
    if (_isServer) {
      _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
    } else {
      final triggers = _triggers;
      _scheduleDelayedHydrating((callback) => triggers.onIdle(callback, timeout: timeout));
    }
  }

  /// `hydrate on immediate` (`ɵɵdeferHydrateOnImmediate`).
  void hydrateOnImmediate() {
    details._trackTrigger('hydrate on immediate');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    _hydrateTriggers[DeferBlockTrigger.immediate] = null;
    if (_isServer) {
      _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
    } else {
      triggerHydrationFromBlockName(_injector, ssrUniqueId!);
    }
  }

  /// `hydrate on timer(delay)` (`ɵɵdeferHydrateOnTimer`).
  void hydrateOnTimer(int delay) {
    details._trackTrigger('hydrate on timer(${delay}ms)');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    _hydrateTriggers[DeferBlockTrigger.timer] = HydrateTriggerDetails.timer(delay);
    if (_isServer) {
      _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
    } else {
      final triggers = _triggers;
      _scheduleDelayedHydrating((callback) => triggers.onTimer(delay, callback));
    }
  }

  /// `hydrate on hover` (`ɵɵdeferHydrateOnHover`). In the browser, the
  /// hydration is triggered by event replay (the block's root elements have
  /// `jsaction` attributes).
  void hydrateOnHover() {
    details._trackTrigger('hydrate on hover');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    _hydrateTriggers[DeferBlockTrigger.hover] = null;
    if (_isServer) _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
  }

  /// `hydrate on interaction` (`ɵɵdeferHydrateOnInteraction`). In the
  /// browser, the hydration is triggered by event replay.
  void hydrateOnInteraction() {
    details._trackTrigger('hydrate on interaction');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    _hydrateTriggers[DeferBlockTrigger.interaction] = null;
    if (_isServer) _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
  }

  /// `hydrate on viewport` (`ɵɵdeferHydrateOnViewport`). In the browser,
  /// the trigger is set up at bootstrap from the serialized block data (the
  /// instruction does not run for dehydrated content).
  void hydrateOnViewport([Map<String, Object?>? options]) {
    details._trackTrigger('hydrate on viewport');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    _hydrateTriggers[DeferBlockTrigger.viewport] =
        options == null ? null : HydrateTriggerDetails.viewport(options);
    if (_isServer) _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
  }

  /// `hydrate when <expression>` (`ɵɵdeferHydrateWhen`), called in the
  /// update pass.
  void hydrateWhen(Object? rawValue) {
    details._trackTrigger('hydrate when <expression>');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    if (!_bindingUpdated(_hydrateWhenValue, rawValue)) return;
    _hydrateWhenValue = rawValue;
    _hydrateTriggers[DeferBlockTrigger.when] = null;
    if (_isServer) {
      _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
    } else {
      final prevConsumer = setActiveConsumer(null);
      try {
        if (truthy(rawValue)) triggerHydrationFromBlockName(_injector, ssrUniqueId!);
      } finally {
        setActiveConsumer(prevConsumer);
      }
    }
  }

  /// `hydrate never` (`ɵɵdeferHydrateNever`): the server-rendered content
  /// is never hydrated.
  void hydrateNever() {
    details._trackTrigger('hydrate never');
    if (!_shouldAttachTrigger(DeferTriggerType.hydrate)) return;
    _hydrateTriggers[DeferBlockTrigger.never] = null;
    if (_isServer) _triggerDeferBlock(DeferTriggerType.hydrate, sync: true);
  }

  /// Port of `scheduleDelayedHydrating`.
  void _scheduleDelayedHydrating(void Function() Function(void Function() callback) scheduleFn) {
    // Hydration is only triggered in the browser (not delaying the server
    // response).
    if (_isServer) return;
    final injector = _injector;
    final id = ssrUniqueId!;
    final cleanup = scheduleFn(() => triggerHydrationFromBlockName(injector, id));
    _storeTriggerCleanupFn(DeferTriggerType.hydrate, cleanup);
  }

  /// Triggers the block for its hydration: renders the main content (over
  /// the server-rendered one) once the dependencies are loaded (Angular's
  /// `triggerDeferBlock(TriggerType.Hydrate, ...)`).
  void triggerForHydration() => _triggerDeferBlock(DeferTriggerType.hydrate);

  /// `when <expression>` (`ɵɵdeferWhen`), called in the update pass.
  void when(Object? rawValue) {
    details._trackTrigger('when <expression>');
    if (!_shouldAttachTrigger(DeferTriggerType.regular)) return;
    if (!_bindingUpdated(_whenValue, rawValue)) return;
    _whenValue = rawValue;
    final prevConsumer = setActiveConsumer(null);
    try {
      final value = truthy(rawValue);
      if (!value && _state == -1) {
        _renderPlaceholder();
      } else if (value && (_state == -1 || _state == DeferBlockState.placeholder.index)) {
        _triggerDeferBlock(DeferTriggerType.regular, sync: true);
      }
    } finally {
      setActiveConsumer(prevConsumer);
    }
  }

  /// `prefetch when <expression>` (`ɵɵdeferPrefetchWhen`).
  void prefetchWhen(Object? rawValue) {
    details._trackTrigger('prefetch when <expression>');
    if (!_shouldAttachTrigger(DeferTriggerType.prefetch)) return;
    if (!_bindingUpdated(_prefetchWhenValue, rawValue)) return;
    _prefetchWhenValue = rawValue;
    final prevConsumer = setActiveConsumer(null);
    try {
      if (truthy(rawValue) && details.loadingState == DeferDependenciesLoadingState.notStarted) {
        _triggerResourceLoading();
      }
    } finally {
      setActiveConsumer(prevConsumer);
    }
  }

  bool _bindingUpdated(Object? previous, Object? value) {
    if (identical(previous, _unset)) return true;
    if (looseIdentical(previous, value)) return false;
    if (ngDevModeEnabled && isInCheckNoChangesMode) {
      checkNoChangesBinding(previous, value);
      return false;
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Triggering (triggering.ts)
  // ---------------------------------------------------------------------------

  /// Port of `scheduleDelayedTrigger`.
  void _scheduleDelayedTrigger(void Function() Function(void Function() callback) scheduleFn) {
    _renderPlaceholder();
    // Avoid scheduling timers that would delay the server response.
    if (!_shouldTriggerDeferBlock(DeferTriggerType.regular)) return;
    final cleanup = scheduleFn(() => _triggerDeferBlock(DeferTriggerType.regular));
    _storeTriggerCleanupFn(DeferTriggerType.regular, cleanup);
  }

  /// Port of `scheduleDelayedPrefetching`.
  void _scheduleDelayedPrefetching(void Function() Function(void Function() callback) scheduleFn) {
    if (_isServer) return;
    if (details.loadingState == DeferDependenciesLoadingState.notStarted) {
      final cleanup = scheduleFn(_triggerPrefetching);
      _storeTriggerCleanupFn(DeferTriggerType.prefetch, cleanup);
    }
  }

  void _onDomTrigger(Object? Function() target, bool inPlaceholder,
      void Function() Function(Object element, void Function() callback) register) {
    if (!_shouldAttachTrigger(DeferTriggerType.regular)) return;
    _renderPlaceholder();
    if (!_isServer) {
      _registerDomTrigger(target, inPlaceholder, register, () => _triggerDeferBlock(DeferTriggerType.regular),
          DeferTriggerType.regular);
    }
  }

  void _prefetchOnDomTrigger(Object? Function() target, bool inPlaceholder,
      void Function() Function(Object element, void Function() callback) register) {
    if (!_shouldAttachTrigger(DeferTriggerType.prefetch)) return;
    if (details.loadingState == DeferDependenciesLoadingState.notStarted) {
      _registerDomTrigger(target, inPlaceholder, register, _triggerPrefetching, DeferTriggerType.prefetch);
    }
  }

  /// Port of `registerDomTrigger`: polls after every render until the
  /// trigger element exists, then registers the platform listener.
  void _registerDomTrigger(Object? Function() target, bool inPlaceholder,
      void Function() Function(Object element, void Function() callback) register, void Function() callback,
      DeferTriggerType type) {
    if (!_shouldTriggerDeferBlock(type)) return;
    final zone = _injector.get<NgZone?>(NgZone, optional: true);
    late final AfterRenderRef poll;
    void pollDomTrigger() {
      // The block's view was destroyed: nothing to do.
      if (hostView.destroyed) {
        poll.destroy();
        return;
      }
      // The block was loaded before the trigger was resolved.
      if (_state != -1 && _state != DeferBlockState.placeholder.index) {
        poll.destroy();
        return;
      }
      final triggerView = inPlaceholder ? placeholderView : hostView;
      // Keep polling until the placeholder is rendered.
      if (triggerView == null) return;
      poll.destroy();
      if (triggerView.destroyed) return;
      final element = target();
      if (element == null) return;
      var cleanedUp = false;
      void Function()? remove;
      void cleanup() {
        if (cleanedUp) return;
        cleanedUp = true;
        remove?.call();
      }

      void trigger() {
        // The listener of a trigger in another view is cleaned up with it.
        if (!identical(triggerView, hostView)) cleanup();
        callback();
      }

      // Render hooks, and the listeners they add, run outside the zone.
      remove = register(element, zone == null ? trigger : () => zone.run(trigger));
      // A trigger in the placeholder removes its listeners when the
      // placeholder is destroyed; the block's own cleanup covers the rest.
      if (!identical(triggerView, hostView)) triggerView.onDestroy(cleanup);
      _storeTriggerCleanupFn(type, cleanup);
    }

    poll = afterEveryRender(pollDomTrigger, phase: AfterRenderPhase.read, injector: _injector);
  }

  /// Port of `triggerPrefetching`.
  void _triggerPrefetching() => _triggerResourceLoading();

  /// Port of `triggerResourceLoading`: starts loading the block's
  /// dependencies unless it already started.
  Future<void> _triggerResourceLoading() {
    if (details.loadingState != DeferDependenciesLoadingState.notStarted) {
      return details.loadingFuture ?? Future<void>.value();
    }
    details.loadingState = DeferDependenciesLoadingState.inProgress;
    // Prefetching is triggered: remove the prefetch triggers.
    _invokeTriggerCleanupFns(DeferTriggerType.prefetch);

    var dependenciesFn = details.dependencyResolverFn;
    if (ngDevModeEnabled) {
      final interceptor =
          _injector.get<DeferBlockDependencyInterceptor?>(DEFER_BLOCK_DEPENDENCY_INTERCEPTOR, optional: true);
      if (interceptor != null) dependenciesFn = interceptor.intercept(dependenciesFn);
    }

    // The application is not stable while dependencies load. As Angular's
    // public `PendingTasks.add()`, the removal notifies the scheduler first:
    // stability holds until the next tick, which checks the main content
    // rendered once the dependencies loaded (SSR serializes it checked).
    final tasks = _injector.get<PendingTasksInternal?>(PendingTasksInternal, optional: true);
    final taskId = tasks?.add();
    // The application may be destroyed by the time the dependencies load.
    final scheduler = _injector.get<ChangeDetectionScheduler?>(ChangeDetectionScheduler, optional: true);
    void removeTask() {
      if (taskId == null) return;
      scheduler?.notify(NotificationSource.pendingTaskRemoved);
      tasks!.remove(taskId);
    }

    if (dependenciesFn == null) {
      // All dependencies are loaded eagerly.
      final future = Future<void>.value().then((_) {
        details.loadingFuture = null;
        details.loadingState = DeferDependenciesLoadingState.complete;
        removeTask();
      });
      details.loadingFuture = future;
      return future;
    }

    final settled = <Future<(bool, Object?)>>[];
    try {
      for (final dependency in dependenciesFn()) {
        settled.add(dependency is Future<Object?>
            ? dependency.then<(bool, Object?)>((v) => (true, v), onError: (Object e) => (false, e))
            : Future.value((true, dependency)));
      }
    } catch (e) {
      settled.add(Future.value((false, e)));
    }
    final loading = Future.wait(settled).then((results) {
      Object? failedReason;
      var failed = false;
      for (final (ok, value) in results) {
        if (!ok) {
          failed = true;
          failedReason = value;
          break;
        }
      }
      if (failed) {
        details.loadingState = DeferDependenciesLoadingState.failed;
        if (!details.hasError) {
          var message = '';
          if (ngDevModeEnabled) {
            final name = details.componentName;
            final location = name == null ? '' : " (used in the '$name' component template)";
            message = 'Loading dependencies for `@defer` block failed, '
                'but no `@error` block was configured$location. '
                'Consider using the `@error` block to render an error state.';
            if (failedReason != null) {
              message += '\n\nThe loading resulted in the following error:\n\n$failedReason';
            }
          }
          hostView.handleUncaughtError(RuntimeError(_deferLoadingFailed, message), StackTrace.current);
        }
      } else {
        details.loadingState = DeferDependenciesLoadingState.complete;
        // Angular registers the loaded directive/pipe definitions in the
        // main block's registries here. ngx binds directives at compile
        // time: the generated dependency function loads the deferred
        // generated libraries (`loadLibrary()`) and registers their
        // injectables (`ngxInit()`) before completing, and the main block's
        // view reaches the definitions through the deferred prefixes. There
        // are no NgModules whose providers would be collected.
      }
    });
    details.loadingFuture = loading;
    return loading.whenComplete(() {
      details.loadingFuture = null;
      removeTask();
    });
  }

  /// Port of `triggerDeferBlock`.
  void _triggerDeferBlock(DeferTriggerType type, {bool sync = false}) {
    if (!_shouldTriggerDeferBlock(type)) return;
    // The block is triggered: remove every trigger.
    _invokeAllTriggerCleanupFns();
    switch (details.loadingState) {
      case DeferDependenciesLoadingState.notStarted:
        _renderState(DeferBlockState.loading, sync: sync);
        _triggerResourceLoading();
        // The dependencies may have completed synchronously.
        if (details.loadingState == DeferDependenciesLoadingState.inProgress) {
          _renderStateAfterResourceLoading();
        }
      case DeferDependenciesLoadingState.inProgress:
        _renderState(DeferBlockState.loading, sync: sync);
        _renderStateAfterResourceLoading();
      case DeferDependenciesLoadingState.complete:
        _renderState(DeferBlockState.complete, sync: sync);
      case DeferDependenciesLoadingState.failed:
        _renderState(DeferBlockState.error, sync: sync);
    }
  }

  /// Port of `renderDeferStateAfterResourceLoading`.
  void _renderStateAfterResourceLoading() {
    details.loadingFuture!.then((_) {
      if (details.loadingState == DeferDependenciesLoadingState.complete) {
        _renderState(DeferBlockState.complete);
      } else if (details.loadingState == DeferDependenciesLoadingState.failed) {
        _renderState(DeferBlockState.error);
      }
    });
  }

  /// Port of `shouldAttachTrigger`.
  bool _shouldAttachTrigger(DeferTriggerType type) => switch (type) {
        DeferTriggerType.regular => _shouldAttachRegularTrigger(),
        DeferTriggerType.hydrate => !_shouldAttachRegularTrigger(),
        // Prefetching only happens in the browser.
        DeferTriggerType.prefetch => !_isServer,
      };

  /// Port of `shouldAttachRegularTrigger`: regular and hydrate triggers
  /// exclude each other.
  bool _shouldAttachRegularTrigger() {
    final incrementalHydrationEnabled = _isIncrementalHydrationEnabled;
    // The server activates regular triggers unless the block has hydrate
    // triggers and incremental hydration is enabled.
    if (_isServer) return !incrementalHydrationEnabled || !details.hasHydrateTriggers;
    // In the browser, a block the server rendered for incremental hydration
    // waits for its hydrate triggers.
    return !(details.hasHydrateTriggers && ssrUniqueId != null && incrementalHydrationEnabled);
  }

  /// Port of `shouldTriggerDeferBlock`.
  bool _shouldTriggerDeferBlock(DeferTriggerType type) {
    // The server renders placeholders and never triggers regular triggers.
    if (type == DeferTriggerType.regular && _isServer) return false;
    final config = _injector.get<DeferBlockConfig?>(DEFER_BLOCK_CONFIG, optional: true);
    return config?.behavior != DeferBlockBehavior.manual;
  }

  // ---------------------------------------------------------------------------
  // Rendering (rendering.ts)
  // ---------------------------------------------------------------------------

  void _renderPlaceholder() => _renderState(DeferBlockState.placeholder, sync: true);

  /// Renders [newState] (the testing API's `DeferBlockFixture.render`):
  /// `minimum` / `after` timing is skipped.
  void renderState(DeferBlockState newState) => _renderState(newState, skipTimerScheduling: true);

  /// Starts loading the dependencies and renders the main content (or the
  /// error block) when they are loaded, as a trigger firing would.
  void trigger() => _triggerDeferBlock(DeferTriggerType.regular, sync: true);

  /// Starts loading the block's dependencies, unless it already started, and
  /// completes once they are loaded or failed (Angular's
  /// `triggerResourceLoading`, used by the testing `DeferBlockFixture`).
  Future<void> triggerResourceLoading() => _triggerResourceLoading();

  /// Whether the block declares a sub-block for [state] (the main content
  /// always exists).
  bool hasStateTemplate(DeferBlockState state) => switch (state) {
        DeferBlockState.placeholder => details.hasPlaceholder,
        DeferBlockState.loading => details.hasLoading,
        DeferBlockState.error => details.hasError,
        DeferBlockState.complete => true,
      };

  /// Port of `renderDeferBlockState`. [sync] is true when called from the
  /// host view's creation or update pass, whose errors propagate.
  void _renderState(DeferBlockState newState, {bool skipTimerScheduling = false, bool sync = false}) {
    // The loading was asynchronous: the view may be gone.
    if (hostView.destroyed) return;
    // Never go back to a state before the server-rendered one.
    final ssrState = ssrBlockState;
    if (ssrState != null && newState.index < ssrState) return;
    final next = _nextState;
    if (_state < newState.index && (next == null ? -1 : next.index) < newState.index) {
      // Timers would delay the server response.
      final needsScheduling = !skipTimerScheduling && !_isServer && details.usesTimerScheduling;
      try {
        if (needsScheduling) {
          _applyStateWithScheduling(newState);
        } else {
          _applyState(newState);
        }
      } catch (e, st) {
        // Executing inside the host view's creation or update pass (the
        // `@placeholder`, `@loading`, `when` or an already loaded block):
        // the pass aborts and enclosing error boundaries handle the error
        // like any other template error.
        if (sync) rethrow;
        // Asynchronous transitions (after loading, timers, DOM triggers, the
        // testing API) route the error through the enclosing error
        // boundaries before the application's error handler.
        try {
          handleViewError(hostView, e, st);
        } catch (unhandled, unhandledStack) {
          hostView.handleUncaughtError(unhandled, unhandledStack);
        }
      }
    }
  }

  /// Port of `applyDeferBlockState`.
  void _applyState(DeferBlockState newState) {
    final profiling = ngDevModeEnabled && profilerEnabled;
    if (profiling) profiler(ProfilerEvent.deferBlockStateStart);
    final view = _factory(newState);
    if (view != null) {
      _state = newState.index;
      if (views.isNotEmpty) remove(0);
      insert(view, 0);
      markViewForRefresh(view);
      if (newState == DeferBlockState.complete || newState == DeferBlockState.error) {
        final callbacks = _onCompleteFns;
        if (callbacks != null) {
          _onCompleteFns = null;
          for (final callback in callbacks) {
            callback();
          }
        }
      }
    }
    if (profiling) profiler(ProfilerEvent.deferBlockStateEnd);
  }

  /// Port of `applyDeferBlockStateWithScheduling`.
  void _applyStateWithScheduling(DeferBlockState newState) {
    final now = clockNowMillis();
    final frozenUntil = _stateIsFrozenUntil;
    if (frozenUntil == null || frozenUntil <= now) {
      _stateIsFrozenUntil = null;
      final loadingAfter = details.loadingAfterTime;
      final inLoadingAfterPhase = _loadingAfterCleanupFn != null;
      if (newState == DeferBlockState.loading && loadingAfter != null && !inLoadingAfterPhase) {
        // Show `@loading` only if loading takes longer than `after`.
        _nextState = newState;
        _loadingAfterCleanupFn = _scheduleUpdate(loadingAfter);
      } else {
        // Loading finished before `after`: cancel the pending `@loading`.
        if (newState.index > DeferBlockState.loading.index && inLoadingAfterPhase) {
          _loadingAfterCleanupFn!();
          _loadingAfterCleanupFn = null;
          _nextState = null;
        }
        _applyState(newState);
        final duration = _minimumDurationForState(newState);
        if (duration != null) {
          _stateIsFrozenUntil = now + duration;
          _scheduleUpdate(duration);
        }
      }
    } else {
      // The current state is shown for its `minimum` duration: render the
      // requested state afterwards.
      _nextState = newState;
    }
  }

  int? _minimumDurationForState(DeferBlockState state) => switch (state) {
        DeferBlockState.placeholder => details.placeholderMinimumTime,
        DeferBlockState.loading => details.loadingMinimumTime,
        _ => null,
      };

  /// Port of `scheduleDeferBlockUpdate`.
  void Function() _scheduleUpdate(int timeout) => _triggers.onTimer(timeout, () {
        final nextState = _nextState;
        _stateIsFrozenUntil = null;
        _nextState = null;
        if (nextState != null) _renderState(nextState);
      });

  /// Registers [callback] to run once the main content or the error block
  /// is rendered (Angular's `onDeferBlockCompletion`).
  void onComplete(void Function() callback) => (_onCompleteFns ??= []).add(callback);

  // ---------------------------------------------------------------------------
  // Cleanup (cleanup.ts)
  // ---------------------------------------------------------------------------

  void _storeTriggerCleanupFn(DeferTriggerType type, void Function() cleanup) {
    switch (type) {
      case DeferTriggerType.prefetch:
        (_prefetchTriggerCleanupFns ??= []).add(cleanup);
      case DeferTriggerType.regular:
        (_triggerCleanupFns ??= []).add(cleanup);
      case DeferTriggerType.hydrate:
        (_hydrateTriggerCleanupFns ??= []).add(cleanup);
    }
  }

  void _invokeTriggerCleanupFns(DeferTriggerType type) {
    final List<void Function()>? fns;
    switch (type) {
      case DeferTriggerType.prefetch:
        fns = _prefetchTriggerCleanupFns;
        _prefetchTriggerCleanupFns = null;
      case DeferTriggerType.regular:
        fns = _triggerCleanupFns;
        _triggerCleanupFns = null;
      case DeferTriggerType.hydrate:
        fns = _hydrateTriggerCleanupFns;
        _hydrateTriggerCleanupFns = null;
    }
    if (fns == null) return;
    for (final fn in fns) {
      fn();
    }
  }

  void _invokeAllTriggerCleanupFns() {
    _invokeTriggerCleanupFns(DeferTriggerType.prefetch);
    _invokeTriggerCleanupFns(DeferTriggerType.regular);
    _invokeTriggerCleanupFns(DeferTriggerType.hydrate);
  }
}

/// `RuntimeErrorCode.DEFER_LOADING_FAILED` (NG0750).
const int _deferLoadingFailed = -750;
