// Port of angular/packages/core/src/application/application_ref.ts
// (tick / synchronize / synchronizeOnce / dirty flags) and
// application_tokens.ts.
import 'dart:async';

import 'application_init.dart';
import 'debug/debug_registry.dart' as debug;
import 'debug/profiler.dart' show ProfilerEvent, profiler, profilerEnabled;
import 'di/chained_injector.dart';
import 'di/injector.dart';
import 'signals/signals.dart'
    show
        EffectScheduler,
        QueueEffectScheduler,
        SchedulableEffect,
        effectSchedulerResolver,
        destroyRegistrarResolver,
        DestroyRegistrar,
        viewEffectResolver;
import 'render/after_render.dart';
import 'render/dom_adapter.dart';
import '../animations/browser_animation_builder.dart' show ensureAnimationBuilderInjectable;
import 'render/dom_renderer_factory.dart' show ensureRendererInjectables;
import 'render/renderer.dart';
import 'render/shared_styles_host.dart';
import 'image_performance_warning.dart';
import 'platform.dart';
import 'tracing.dart';
import 'view/change_detection_scheduler.dart';
import 'view/dynamic_component.dart' show Binding, createDynamicComponent, usesShadowDom;
import 'view/view.dart';
import 'zone/ng_zone.dart';
import 'zone/ng_zone_scheduling.dart';

export 'application_init.dart';

/// The platform's document (browser `Document` or server `SDocument`).
const InjectionToken<Object> DOCUMENT = InjectionToken<Object>('DocumentToken');

/// `'browser'` or `'server'`.
const InjectionToken<String> PLATFORM_ID = InjectionToken<String>('Platform ID');

const InjectionToken<String> APP_ID = InjectionToken<String>('AppId');

/// The [Content Security Policy](https://web.dev/strict-csp/) nonce applied
/// to the inline styles and scripts the framework inserts. When not provided,
/// it is read from the `ngCspNonce` attribute of the application root node
/// (Angular's `CSP_NONCE`).
// ignore: constant_identifier_names
const InjectionToken<String?> CSP_NONCE = InjectionToken<String?>('CSP nonce', factory: _cspNonceFromDocument);

String? _cspNonceFromDocument() {
  // The token is used by renderers, so it must be available before the root
  // component exists: look the root node up in the document (a shallow
  // search, the app is not rendered yet).
  final dom = inject<DomAdapter?>(DomAdapter, optional: true);
  if (dom == null) return null;
  final root = dom.querySelector(dom.body, '[ngCspNonce]');
  final nonce = root == null ? null : dom.getAttribute(root, 'ngCspNonce');
  return nonce == null || nonce.isEmpty ? null : nonce;
}

/// Called with the root ComponentRef after bootstrap.
const InjectionToken<List<Object?>> APP_BOOTSTRAP_LISTENER = InjectionToken<List<Object?>>('appBootstrapListener');

/// How errors of the application (change detection, listeners of root
/// components) are reported (Angular's `INTERNAL_APPLICATION_ERROR_HANDLER`).
/// Defaults to the [ErrorHandler]; TestBed provides one that rethrows.
// ignore: constant_identifier_names
const InjectionToken<void Function(Object error, StackTrace? stackTrace)> INTERNAL_APPLICATION_ERROR_HANDLER =
    InjectionToken<void Function(Object error, StackTrace? stackTrace)>('internal error handler');

bool isPlatformBrowser(String platformId) => platformId == 'browser';
bool isPlatformServer(String platformId) => platformId == 'server';

/// Dirty flags of the application (Angular's `ApplicationRefDirtyFlags`).
abstract final class AppDirtyFlags {
  static const int none = 0;
  static const int viewTreeGlobal = 1 << 0;
  static const int viewTreeTraversal = 1 << 1;
  static const int viewTreeCheck = 1 << 2;
  static const int viewTreeAny = viewTreeGlobal | viewTreeTraversal | viewTreeCheck;
  static const int afterRender = 1 << 3;
  static const int rootEffects = 1 << 4;
}

/// Hook used by the signals layer to flush dirty root effects during ticks.
typedef RootEffectFlusher = void Function();

/// A reference to a running application (Angular's `ApplicationRef`).
class ApplicationRef {
  ApplicationRef._(this.injector, this.renderer, this.pendingTasks, this.errorHandler);

  final EnvironmentInjector injector;
  final Renderer renderer;
  final PendingTasksInternal pendingTasks;
  final ErrorHandler errorHandler;
  late final ZonelessScheduler scheduler;
  late final AfterRenderImpl _afterRender;

  /// The optional tracing service, and its snapshot of the operation that
  /// scheduled the next tick (Angular's `tracingSnapshot`).
  TracingService? _tracing;
  TracingSnapshot? _tracingSnapshot;

  /// Runs a tick in the context of the operation that scheduled it, if known.
  void _traceTick(void Function() tick) {
    final snapshot = _tracingSnapshot;
    if (snapshot == null) return tick();
    snapshot.run(TracingAction.changeDetection, tick);
  }

  void _disposeTracingSnapshot() {
    _tracingSnapshot?.dispose();
    _tracingSnapshot = null;
  }

  final List<View> _views = [];

  /// Root views of test fixtures (Angular's `allTestViews`): checked by
  /// [tick] while [includeAllTestViews] is set (`ComponentFixture
  /// .detectChanges`, `TestBed.tick`). Only used by `package:ngx_next/testing.dart`.
  final Set<View> allTestViews = {};

  /// Root views of fixtures with automatic change detection (Angular's
  /// `autoDetectTestViews`): checked by every tick, like attached views.
  final Set<View> autoDetectTestViews = {};

  /// See [allTestViews].
  bool includeAllTestViews = false;

  /// Test views whose dev-mode `checkNoChanges` pass is skipped by the
  /// current tick (`ComponentFixture.detectChanges(checkNoChanges: false)`).
  Set<View>? skipCheckNoChangesViews;

  /// The views checked by a tick (Angular's `allViews`).
  List<View> _viewsToCheck() {
    final tests = includeAllTestViews ? allTestViews : autoDetectTestViews;
    if (tests.isEmpty) return List<View>.of(_views);
    return [...tests, ..._views];
  }

  final List<ComponentRef<Object?>> components = [];
  final List<Type> componentTypes = [];

  int _dirtyFlags = AppDirtyFlags.none;
  bool _runningTick = false;

  /// Whether some application is being checked by one of its ticks, rather
  /// than a view by `detectChanges()` alone.
  static bool get isTicking => _ticking > 0;
  static int _ticking = 0;

  /// See [provideCheckNoChangesConfig].
  late final bool _exhaustiveCheckNoChanges =
      injector.get<bool?>(_useExhaustiveCheckNoChanges, optional: true) ?? false;
  bool _destroyed = false;

  /// False with `provideZoneChangeDetection` (Angular's `ZONELESS_ENABLED`).
  bool _zonelessEnabled = true;

  /// Flushes root effects; installed by the signals integration.
  RootEffectFlusher? rootEffectFlusher;
  bool Function()? hasDirtyRootEffects;

  final StreamController<void> _afterTick = StreamController<void>.broadcast(sync: true);
  Stream<void> get afterTick => _afterTick.stream;

  bool get destroyed => _destroyed;
  List<View> get views => List.unmodifiable(_views);
  int get viewCount => _views.length;

  /// Resolves once there is no pending work (Angular's `whenStable`).
  Future<void> whenStable() => pendingTasks.whenStable();

  bool get isStable => !pendingTasks.hasPendingTasks;

  void _notify(NotificationSource source) {
    switch (source) {
      case NotificationSource.markAncestorsForTraversal:
      case NotificationSource.deferBlockStateUpdate:
      case NotificationSource.signal:
      case NotificationSource.viewEffect:
      case NotificationSource.customElement:
        _dirtyFlags |= AppDirtyFlags.viewTreeTraversal;
      case NotificationSource.debugApplyChanges:
      case NotificationSource.markForCheck:
      case NotificationSource.listener:
      case NotificationSource.setInput:
        _dirtyFlags |= AppDirtyFlags.viewTreeCheck;
      case NotificationSource.rootEffect:
        _dirtyFlags |= AppDirtyFlags.rootEffects;
      case NotificationSource.pendingTaskRemoved:
        break;
      case NotificationSource.viewDetachedFromDom:
      case NotificationSource.viewAttached:
      case NotificationSource.renderHook:
      case NotificationSource.asyncAnimationsLoaded:
        _dirtyFlags |= AppDirtyFlags.afterRender;
    }
    // Attributes the resulting change detection to the context that
    // produced the notification.
    final tracing = _tracing;
    if (tracing != null) _tracingSnapshot = tracing.snapshot(_tracingSnapshot);
  }

  /// Bootstraps [def] into [hostElement] (or the element matching its
  /// selector), inside the application's `NgZone`. Angular's
  /// `ApplicationRef.bootstrap`.
  ///
  /// The component resolves tokens from [environmentInjector] (default: the
  /// application's injector), which must be the application's injector or
  /// one of its descendants (Angular's `ComponentFactory.create` with an
  /// environment injector; AngularDart's `runApp` creates the user's
  /// injector under the application's one).
  ///
  /// [bindings] bind the inputs and outputs of the component.
  ComponentRef<C> bootstrap<C>(ComponentDef<C> def,
      {Object? hostElement, Injector? environmentInjector, List<Binding> bindings = const []}) {
    final ngZone = injector.get<NgZone?>(NgZone, optional: true);
    if (ngZone == null || ngZone is NoopNgZone) return _bootstrap(def, hostElement, environmentInjector, bindings);
    return ngZone.run(() => _bootstrap(def, hostElement, environmentInjector, bindings));
  }

  ComponentRef<C> _bootstrap<C>(
      ComponentDef<C> def, Object? hostElement, Injector? environmentInjector, List<Binding> bindings) {
    if (ngDevModeEnabled) {
      debug.debugRegisterApplication(this);
      if (profilerEnabled) profiler(ProfilerEvent.bootstrapComponentStart);
    }
    // With hydration, the server-rendered content of the host is kept and
    // claimed by the component's views (Angular's `shouldClearHostElement`).
    final hydration = renderer.hydration;
    final host = renderer.selectRootElement(hostElement ?? def.selector, preserveContent: hydration != null || usesShadowDom(def));
    hydration?.prepareRoot(host);
    final ref = createDynamicComponent(
      def,
      renderer: renderer,
      hostElement: host,
      // Angular's createRootViewInjector: element-only lookups
      // (ChainedInjector's NOT_FOUND_CHECK_ONLY_ELEMENT_INJECTOR) stop at the
      // root instead of reaching the application's environment injector.
      parentInjector: ChainedInjector(Injector.nullInjector, environmentInjector ?? injector),
      errorHandler: errorHandler,
      scheduler: scheduler,
      bindings: bindings,
    );
    final rootView = ref.rootView!;
    components.add(ref);
    componentTypes.add(def.type);
    attachView(rootView);
    ref.onDestroy(() {
      components.remove(ref);
      componentTypes.remove(def.type);
      detachView(rootView);
    });
    tick();
    final listeners = injector.get<List<Object?>?>(APP_BOOTSTRAP_LISTENER, optional: true);
    if (listeners != null) {
      for (final l in listeners) {
        (l! as void Function(ComponentRef<Object?>))(ref);
      }
    }
    if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.bootstrapComponentEnd, ref);
    return ref;
  }

  /// Attaches a view to the application: it is checked by every [tick], until
  /// it is destroyed or passed to [detachView].
  void attachView(ViewRef viewRef) {
    final view = viewRef as View;
    _views.add(view);
    scheduler.notify(NotificationSource.viewAttached);
    view.attachedToApplication(detachView);
  }

  void detachView(ViewRef viewRef) {
    final view = viewRef as View;
    if (_views.remove(view)) view.detachedFromApplication();
  }

  /// Runs change detection over the whole application (Angular's `tick`).
  void tick() {
    if (_destroyed) throw StateError('NG0406: This instance of ApplicationRef has already been destroyed.');
    if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.changeDetectionStart);
    if (_runningTick) {
      if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.changeDetectionEnd);
      throw StateError('NG0101: ApplicationRef.tick is called recursively');
    }
    _traceTick(_tickImpl);
  }

  void _tickImpl() {
    _runningTick = true;
    _ticking++;
    try {
      // Explicit tick() is a global check.
      _dirtyFlags |= AppDirtyFlags.viewTreeGlobal;
      _synchronize();
      if (ngDevModeEnabled) _checkNoChanges();
    } catch (e, st) {
      errorHandler.handleError(e, st);
    } finally {
      _runningTick = false;
      _ticking--;
      _disposeTracingSnapshot();
      _afterTick.add(null);
      if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.changeDetectionEnd);
    }
  }

  /// Checks the views notified as changed, now (Angular's internal `_tick`).
  void tickWhereDirty() => _scheduledTick(NotificationSource.listener);

  /// Tick triggered by the scheduler (targeted unless globally requested).
  void _scheduledTick(NotificationSource source) {
    if (_destroyed || _runningTick) return;
    // Nothing to do, for example when only the removal of a pending task
    // notified the scheduler.
    if (_dirtyFlags == AppDirtyFlags.none && !(hasDirtyRootEffects?.call() ?? false)) return;
    // With zones, a scheduled tick that refreshes views is a global check
    // (Angular keeps this for backwards compatibility).
    if (!_zonelessEnabled && _dirtyFlags & AppDirtyFlags.viewTreeAny != 0) {
      _dirtyFlags |= AppDirtyFlags.viewTreeGlobal;
    }
    _traceTick(_scheduledTickImpl);
  }

  void _scheduledTickImpl() {
    _runningTick = true;
    _ticking++;
    if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.changeDetectionStart);
    try {
      _synchronize();
      if (ngDevModeEnabled) _checkNoChanges();
    } catch (e, st) {
      errorHandler.handleError(e, st);
    } finally {
      _runningTick = false;
      _ticking--;
      _disposeTracingSnapshot();
      _afterTick.add(null);
      if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.changeDetectionEnd);
    }
  }

  void _checkNoChanges() {
    final skip = skipCheckNoChangesViews;
    for (final v in _viewsToCheck()) {
      if (skip != null && skip.contains(v)) continue;
      v.checkNoChangesInternal(exhaustive: _exhaustiveCheckNoChanges);
    }
  }

  static const int _maximumRefreshReruns = 10;

  void _synchronize() {
    var runs = 0;
    if (hasDirtyRootEffects?.call() ?? false) _dirtyFlags |= AppDirtyFlags.rootEffects;
    while (_dirtyFlags != AppDirtyFlags.none && runs++ < _maximumRefreshReruns) {
      if (ngDevModeEnabled && profilerEnabled) {
        profiler(ProfilerEvent.changeDetectionSyncStart);
        try {
          _synchronizeOnce();
        } finally {
          profiler(ProfilerEvent.changeDetectionSyncEnd);
        }
      } else {
        _synchronizeOnce();
      }
    }
    if (ngDevModeEnabled && runs >= _maximumRefreshReruns) {
      throw StateError('NG0103: Infinite change detection while refreshing application views. '
          'Ensure views are not calling `markForCheck` on every template execution or '
          'that afterRender hooks always mark views for check.');
    }
  }

  void _synchronizeOnce() {
    if (_dirtyFlags & AppDirtyFlags.rootEffects != 0) {
      _dirtyFlags &= ~AppDirtyFlags.rootEffects;
      rootEffectFlusher?.call();
    }
    var ranDetectChanges = false;
    if (_dirtyFlags & AppDirtyFlags.viewTreeAny != 0) {
      final useGlobalCheck = _dirtyFlags & AppDirtyFlags.viewTreeGlobal != 0;
      _dirtyFlags &= ~AppDirtyFlags.viewTreeAny;
      _dirtyFlags |= AppDirtyFlags.afterRender;
      for (final view in _viewsToCheck()) {
        // Listener/markForCheck notifications mark views RefreshView|Dirty,
        // so targeted mode reaches them (zoneless semantics).
        if (!useGlobalCheck && !requiresRefreshOrTraversal(view)) continue;
        detectChangesInternal(view, useGlobalCheck ? ChangeDetectionMode.global : ChangeDetectionMode.targeted);
        ranDetectChanges = true;
      }
      _dirtyFlags &= ~AppDirtyFlags.viewTreeCheck;
      _syncDirtyFlagsWithViews();
      if (_dirtyFlags & (AppDirtyFlags.viewTreeAny | AppDirtyFlags.rootEffects) != 0) return;
    }
    if (!ranDetectChanges) {
      renderer
        ..begin()
        ..end();
    }
    if (_dirtyFlags & AppDirtyFlags.afterRender != 0) {
      _dirtyFlags &= ~AppDirtyFlags.afterRender;
      _afterRender.execute();
    }
    _syncDirtyFlagsWithViews();
  }

  void _syncDirtyFlagsWithViews() {
    for (final v in _viewsToCheck()) {
      if (requiresRefreshOrTraversal(v)) {
        _dirtyFlags |= AppDirtyFlags.viewTreeTraversal;
        return;
      }
    }
    _dirtyFlags &= ~AppDirtyFlags.viewTreeAny;
    if (hasDirtyRootEffects?.call() ?? false) _dirtyFlags |= AppDirtyFlags.rootEffects;
  }

  final List<void Function()> _onDestroy = [];
  void onDestroy(void Function() cb) => _onDestroy.add(cb);

  void destroy() {
    if (_destroyed) return;
    for (final c in List<ComponentRef<Object?>>.of(components)) {
      c.destroy();
    }
    for (final view in List<View>.of(_views)) {
      view.destroy();
    }
    scheduler.dispose();
    _destroyed = true;
    for (final cb in _onDestroy) {
      cb();
    }
    injector.destroy();
    _afterTick.close();
  }
}

/// Creates an application without bootstrapping a component
/// (Angular's `createApplication`). Platforms call this with their renderer
/// and platform providers.
///
/// [onInitialized] is called when the initializers are done, before the
/// application can become stable: the place to bootstrap its components.
Future<ApplicationRef> createApplicationRef({
  required Renderer renderer,
  required String platformId,
  required Object document,
  List<Object> providers = const [],
  void Function(void Function())? frameScheduler,
  Injector? platformInjector,
  List<Object> platformProviders = const [],
  void Function(ApplicationRef app)? onInitialized,
}) async {
  if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.bootstrapApplicationStart);
  final app = createApplicationRefSync(
      renderer: renderer,
      platformId: platformId,
      document: document,
      providers: providers,
      frameScheduler: frameScheduler,
      platformInjector: platformInjector,
      platformProviders: platformProviders);
  // In the application's zone, like the rest of Angular's `bootstrap`.
  // The application is not stable until then.
  final taskId = app.pendingTasks.add();
  try {
    final initStatus = app.injector.get<ApplicationInitStatus>(ApplicationInitStatus);
    app.injector.get<NgZone>(NgZone).run(initStatus.runInitializers);
    if (!initStatus.done) await initStatus.donePromise;
    // An initializer, or something else meanwhile, may destroy the
    // application.
    if (app.injector.destroyed) return app;
    if (ngDevModeEnabled) app.injector.get<ImagePerformanceWarning>(ImagePerformanceWarning).start();
    onInitialized?.call(app);
  } finally {
    app.pendingTasks.remove(taskId);
  }
  if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.bootstrapApplicationEnd);
  return app;
}

/// Creates an application synchronously, without running its
/// application initializers (see [ApplicationInitStatus]). Used by
/// [createApplicationRef] and by TestBed, whose test module is created
/// synchronously (Angular's `TestBedCompiler.finalize`).
///
/// [platformInjector] is the injector of the platform the application
/// belongs to, which provides [DOCUMENT] and [PLATFORM_ID]. Without it, the
/// application gets its own platform, with [platformProviders].
///
/// The environment initializers run in the NgZone, which ends with a tick,
/// unless [initializeInZone] is false: Angular's TestBed creates its module
/// outside of it.
ApplicationRef createApplicationRefSync({
  required Renderer renderer,
  required String platformId,
  required Object document,
  List<Object> providers = const [],
  void Function(void Function())? frameScheduler,
  Injector? platformInjector,
  List<Object> platformProviders = const [],
  String injectorName = 'Environment Injector',
  bool initializeInZone = true,
}) {
  _installEffectResolvers();
  ensureRendererInjectables();
  ensureAnimationBuilderInjectable();
  final tasks = PendingTasksInternal();
  EnvironmentInjector? ownPlatform;
  if (platformInjector == null) {
    platformInjector = ownPlatform = createPlatformInjector([
      ValueProvider(DOCUMENT, document),
      ValueProvider(PLATFORM_ID, platformId),
      ...platformProviders,
    ]);
    runPlatformInitializers(ownPlatform);
  }
  late ApplicationRef app;
  late final _AppEffectScheduler effects = _AppEffectScheduler(() => app);
  final injector = EnvironmentInjector(
    [
      ValueProvider(PendingTasksInternal, tasks),
      FactoryProvider(
          PendingTasks, () => PendingTasks(tasks, app.scheduler, app.errorHandler, inject<DestroyRef>(DestroyRef))),
      ValueProvider(PLATFORM_RENDERER, renderer),
      ValueProvider(Renderer, renderer),
      const ValueProvider(APP_ID, 'ng'),
      FactoryProvider(ApplicationRef, () => app),
      FactoryProvider(ChangeDetectionScheduler, () => app.scheduler),
      FactoryProvider(EffectScheduler, () => effects),
      FactoryProvider(AfterRenderImpl, () => app._afterRender),
      const FactoryProvider(ApplicationInitStatus, ApplicationInitStatus.new),
      if (ngDevModeEnabled) const FactoryProvider(ImagePerformanceWarning, ImagePerformanceWarning.new),
      // Zoneless by default (Angular's `provideZonelessChangeDetectionInternal`);
      // `provideZoneChangeDetection()` in [providers] overrides it.
      ...provideZonelessChangeDetectionInternal(),
      ..._zoneSchedulingProviders(() => app, tasks),
      // Angular's SHARED_STYLES_HOST: destroyed (removing its styles) with
      // the application.
      FactoryProvider(SharedStylesHost, () => _createSharedStylesHost(renderer, platformId)),
      ...providers,
    ],
    platformInjector,
    name: injectorName,
    scopes: const {'environment', 'root'},
    // They run inside the NgZone, which the injector provides.
    runEnvironmentInitializers: false,
  );
  // The tasks are cleared with the application (in Angular, the injector
  // destroys PendingTasksInternal, which it created).
  injector.onDestroy(tasks.ngOnDestroy);
  if (ownPlatform != null) injector.onDestroy(ownPlatform.destroy);
  tasks.debugTracker = injector.get<DebugTaskTracker?>(DEBUG_TASK_TRACKER, optional: true);
  final ngZone = injector.get<NgZone>(NgZone);
  ApplicationRef initialize() {
    // The renderer is the application's renderer factory. Providers may
    // replace it (Angular's `RendererFactory2` token, e.g. the animation
    // renderer factory of `provideAnimations()` wrapping [PLATFORM_RENDERER]).
    final appRenderer = injector.get<Renderer>(Renderer);
    appRenderer.attachApplication(injector);
    final internalErrorHandler =
        injector.get<void Function(Object, StackTrace?)?>(INTERNAL_APPLICATION_ERROR_HANDLER, optional: true);
    final errorHandler = internalErrorHandler != null
        ? _InternalErrorHandler(internalErrorHandler)
        : injector.get<ErrorHandler?>(ErrorHandler, optional: true) ?? const ErrorHandler();
    app = ApplicationRef._(injector, appRenderer, tasks, errorHandler);
    // `notify` updates the app dirty flags before scheduling a tick.
    final scheduler = app.scheduler = _NotifyingScheduler(app, frameScheduler);
    app._afterRender = AfterRenderImpl(ngZone, scheduler, errorHandler);
    app._tracing = injector.get<TracingService?>(TRACING_SERVICE, optional: true);
    app.rootEffectFlusher = effects.flush;
    app.hasDirtyRootEffects = () => effects.hasPendingEffects;
    if (ngZone is! NoopNgZone) _connectNgZone(app, ngZone, scheduler);
    // A tick the scheduler did not run (manual `ApplicationRef.tick()`, the
    // zone's tick) makes a scheduled one redundant (Angular's scheduler
    // subscribes to `afterTick` in zoneless and zone mode alike). Outside
    // the zone: Dart stream listeners run in the zone they subscribed in.
    final tickSubscription = ngZone.runOutsideAngular(() => app.afterTick.listen((_) => scheduler.applicationTicked(isTestTick: app.includeAllTestViews)));
    injector.onDestroy(tickSubscription.cancel);
    // Destroying the platform destroys its applications.
    final platformListeners = platformInjector!.get<Set<void Function()>?>(PLATFORM_DESTROY_LISTENERS, optional: true);
    if (platformListeners != null) {
      void destroyApplication() => app.destroy();
      platformListeners.add(destroyApplication);
      injector.onDestroy(() => platformListeners.remove(destroyApplication));
    }
    injector.resolveInjectorInitializers();
    return app;
  }

  // Angular's `bootstrap`: the application is initialized in its zone.
  return initializeInZone ? ngZone.run(initialize) : initialize();
}

const InjectionToken<bool> _useExhaustiveCheckNoChanges = InjectionToken<bool>('exhaustive checkNoChanges');

/// Configures the dev-mode check that expressions did not change after they
/// were checked (NG0100). By default OnPush components are checked only when
/// they are dirty; with [exhaustive] they always are, which finds the
/// expressions that change without notifying Angular. With an [interval] (in
/// milliseconds, [exhaustive] only) the application is also checked
/// periodically. Does nothing in production.
EnvironmentProviders provideCheckNoChangesConfig({required bool exhaustive, int? interval}) {
  if (interval != null && !exhaustive) {
    throw ArgumentError.value(interval, 'interval', 'requires exhaustive: true');
  }
  return EnvironmentProviders([
    if (ngDevModeEnabled) ValueProvider(_useExhaustiveCheckNoChanges, exhaustive),
    if (ngDevModeEnabled && interval != null)
      EnvironmentInitializer(() => _checkNoChangesPeriodically(Duration(milliseconds: interval))),
  ]);
}

/// Port of `exhaustiveCheckNoChangesInterval`.
void _checkNoChangesPeriodically(Duration interval) {
  final app = inject<ApplicationRef>(ApplicationRef);
  final ngZone = inject<NgZone>(NgZone);
  Timer? timer;
  void schedule() => timer = Timer(interval, () {
        if (app.destroyed) return;
        if (!app.scheduler.hasScheduledTick && !app._runningTick && !app.scheduler.runningTick) {
          for (final view in app._viewsToCheck()) {
            try {
              view.checkNoChangesInternal(exhaustive: true);
            } catch (e, st) {
              app.errorHandler.handleError(e, st);
            }
          }
        }
        schedule();
      });
  ngZone.runOutsideAngular(schedule);
  inject<DestroyRef>(DestroyRef).onDestroy(() => timer?.cancel());
}

/// The zone-based scheduling services (created only when
/// `provideZoneChangeDetection` initializes them).
List<Provider> _zoneSchedulingProviders(ApplicationRef Function() app, PendingTasksInternal tasks) => [
      FactoryProvider(
          NgZoneChangeDetectionScheduler,
          () => NgZoneChangeDetectionScheduler(
                inject<NgZone>(NgZone),
                app().scheduler,
                isApplicationTicking: () => app()._runningTick,
                tick: () {
                  final a = app();
                  if (!a._destroyed) a.tick();
                },
                errorHandler: app().errorHandler,
              )),
      FactoryProvider(ZoneStablePendingTask, () => ZoneStablePendingTask(inject<NgZone>(NgZone), tasks)),
    ];

/// Wires an application to its (non-noop) [NgZone]: hybrid scheduling, zone
/// errors to the ErrorHandler (Angular's `bootstrap`).
void _connectNgZone(ApplicationRef app, NgZone ngZone, ZonelessScheduler scheduler) {
  final injector = app.injector;
  final zonelessEnabled = injector.get<bool>(ZONELESS_ENABLED);
  app._zonelessEnabled = zonelessEnabled;
  scheduler.attachZone(ngZone,
      zonelessEnabled: zonelessEnabled,
      scheduleInRootZone: injector.get<bool?>(SCHEDULE_IN_ROOT_ZONE, optional: true) ?? false,
      zoneOnly: injector.get<bool>(ZONE_ONLY_CHANGE_DETECTION));
  if (ngDevModeEnabled && injector.get<bool>(PROVIDED_ZONELESS) && injector.get<bool>(PROVIDED_NG_ZONE)) {
    // ignore: avoid_print
    print('NG0408: Both provideZoneChangeDetection and provideZonelessChangeDetection are provided. '
        'This is likely a mistake. Update the application providers to use only one of the two.');
  }
  // Outside the zone: the listener must not re-enter it.
  final removeErrorListener =
      ngZone.runOutsideAngular(() => listenToNgZoneErrors(ngZone, app.errorHandler.handleError));
  injector.onDestroy(removeErrorListener);
}

SharedStylesHost? _createSharedStylesHost(Renderer renderer, String platformId) {
  final dom = renderer.styleDom;
  if (dom == null) return null;
  return SharedStylesHost(dom, inject<String>(APP_ID),
      nonce: inject<String?>(CSP_NONCE, optional: true), serverMode: isPlatformServer(platformId));
}

/// Adapts [INTERNAL_APPLICATION_ERROR_HANDLER] to an [ErrorHandler].
class _InternalErrorHandler extends ErrorHandler {
  _InternalErrorHandler(this._handle);
  final void Function(Object error, StackTrace? stackTrace) _handle;

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => _handle(error, stackTrace);
}

class _NotifyingScheduler extends ZonelessScheduler {
  _NotifyingScheduler(this._app, void Function(void Function())? frameScheduler)
      : super(_app._scheduledTick, _app.pendingTasks,
            frameScheduler: frameScheduler, isApplicationTicking: () => _app._runningTick);
  final ApplicationRef _app;

  @override
  void notify(NotificationSource source) {
    // With zones, listeners do not notify: they usually run inside the
    // Angular zone, which ticks when it stabilizes (they still mark their
    // view dirty, for OnPush components).
    if (!zonelessEnabled && source == NotificationSource.listener) return;
    _app._notify(source);
    super.notify(source);
  }
}

/// Root-effect scheduler of one application: effects are flushed as part of
/// `ApplicationRef.tick` (Angular's `ZoneAwareEffectScheduler`).
class _AppEffectScheduler extends QueueEffectScheduler {
  _AppEffectScheduler(this._app);
  final ApplicationRef Function() _app;

  @override
  void schedule(SchedulableEffect handle) {
    super.schedule(handle);
    if (handle.dirty) _app().scheduler.notify(NotificationSource.rootEffect);
  }
}

bool _resolversInstalled = false;

/// Makes `effect()` use the scheduler and DestroyRef of the current
/// injection context, and create a view effect when that context is the
/// injector of an element of a view (Angular: `inject(ViewContext)`).
void _installEffectResolvers() {
  if (_resolversInstalled) return;
  _resolversInstalled = true;
  viewEffectResolver = (fn) {
    final injector = getCurrentInjector();
    return injector == null ? null : viewOfInjector(injector)?.createViewEffect(fn);
  };
  effectSchedulerResolver = () => getCurrentInjector()?.get<EffectScheduler?>(EffectScheduler, optional: true);
  destroyRegistrarResolver = () {
    final ref = getCurrentInjector()?.get<DestroyRef?>(DestroyRef, optional: true);
    if (ref == null) return null;
    final DestroyRegistrar registrar = ref.onDestroy;
    return registrar;
  };
}
