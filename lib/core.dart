/// ngx_next core: annotations, dependency injection, signals, change
/// detection, view APIs, transfer state and SEO services.
///
/// Mirrors `@angular/core` (+ Title/Meta from `@angular/platform-browser`).
library;

export 'src/core/application_config.dart';
export 'src/core/application_init.dart' show APP_INITIALIZER, ApplicationInitStatus, provideAppInitializer;
export 'src/core/application_ref.dart'
    show
        ApplicationRef,
        DOCUMENT,
        PLATFORM_ID,
        APP_ID,
        CSP_NONCE,
        APP_BOOTSTRAP_LISTENER,
        provideCheckNoChangesConfig,
        isPlatformBrowser,
        isPlatformServer;
export 'src/core/authoring.dart';
export 'src/core/animation/interfaces.dart'
    show ANIMATIONS_DISABLED, MAX_ANIMATION_TIMEOUT, AnimationCallbackEvent, AnimationFunction;
export 'src/core/di/injector.dart'
    show
        InjectionToken,
        Injector,
        EnvironmentInjector,
        Provider,
        ValueProvider,
        FactoryProvider,
        ExistingProvider,
        ClassProvider,
        EnvironmentProviders,
        EnvironmentInitializer,
        makeEnvironmentProviders,
        provideEnvironmentInitializer,
        createEnvironmentInjector,
        NullInjectorError,
        CyclicDependencyError,
        DestroyRef,
        OnDestroy,
        inject,
        runInInjectionContext,
        assertInInjectionContext;
export 'src/core/di/host_tokens.dart' show HostAttributeToken, HOST_TAG_NAME;
export 'src/core/di/inject_async.dart' show injectAsync, onIdle;
export 'src/core/event_emitter.dart' show EventEmitter;
export 'src/core/debug/chrome_dev_tools_performance.dart' show enableProfiling;
export 'src/core/defer/defer.dart'
    show DeferBlockState, DeferBlockBehavior, DeferBlockConfig, DEFER_BLOCK_CONFIG, DependencyResolverFn;
export 'src/core/defer/idle_service.dart' show IDLE_SERVICE, IdleDeadline, IdleService, provideIdleServiceWith;
export 'src/core/defer/triggers.dart' show DeferTriggers;
export 'src/core/image_config.dart' show IMAGE_CONFIG, ImageConfig;
export 'src/core/metadata.dart';
export 'src/core/hydration/cache.dart' show CacheState, CACHE_ACTIVE;
export 'src/core/render/after_render.dart'
    show
        AfterRenderPhase,
        AfterRenderRef,
        RenderPhases,
        RenderPhasesAfterEarlyRead,
        RenderPhasesAfterWrite,
        RenderPhasesAfterMixedReadWrite,
        RenderEffectPhases,
        RenderEffectPhasesAfterEarlyRead,
        RenderEffectPhasesAfterWrite,
        RenderEffectPhasesAfterMixedReadWrite,
        afterNextRender,
        afterNextRenderPhases,
        afterEveryRender,
        afterEveryRenderPhases,
        afterRenderEffect,
        afterRenderEffectPhases;
export 'src/core/render/dom_adapter.dart' show DomAdapter;
export 'src/core/resource/debounce.dart' show debounced, DebounceTimer, DebounceWaitFn;
export 'src/core/resource/from_snapshots.dart' show resourceFromSnapshots;
export 'src/core/resource/resource.dart'
    show
        ResourceStatus,
        ResourceStreamItem,
        ResourceStreamValue,
        ResourceStreamError,
        ResourceSnapshot,
        ResourceValueSnapshot,
        ResourceErrorSnapshot,
        Resource,
        WritableResource,
        ResourceRef,
        ResourceImpl,
        ResourceValueError,
        ResourceDependencyError,
        ResourceParamsStatus,
        ResourceParamsContext,
        ResourceAbortedException,
        ResourceAbortSignal,
        ResourceAbortController,
        ResourceLoaderParams,
        ResourceLoader,
        ResourceStreamingLoader,
        isInParamsFunction,
        setInParamsFunction,
        resource;
export 'src/core/render/dom_renderer_factory.dart'
    show REMOVE_STYLES_ON_COMPONENT_DESTROY, CSS_VAR_NAMESPACE, provideCssVarNamespacing, CssVarNamespacer;
export 'src/core/render/event_manager.dart';
export 'src/core/render/renderer.dart' show Renderer, RendererType, RendererStyleFlags, DomEvent, DomEventTarget, ListenerOptions;
export 'src/core/platform.dart'
    show
        PLATFORM_INITIALIZER,
        PlatformRef,
        assertPlatform,
        createPlatform,
        createPlatformFactory,
        destroyPlatform,
        getPlatform,
        providePlatformInitializer;
export 'src/core/rxjs_interop.dart';
export 'src/core/signals/signals.dart';
export 'src/core/platform_tokens.dart' show REQUEST, REQUEST_CONTEXT, RESPONSE_INIT, ResponseInit;
export 'src/core/stability_debug.dart' show provideStabilityDebugging;
export 'src/core/testability.dart' show GetTestability, TESTABILITY_GETTER, Testability, TestabilityRegistry;
export 'src/core/tracing.dart' show TRACING_SERVICE, TracingAction, TracingService, TracingSnapshot;
export 'src/core/transfer_state.dart';
export 'src/core/view/change_detection_scheduler.dart' show PendingTasks, ChangeDetectionScheduler;
export 'src/core/view/component_mirror.dart' show ComponentMirror, reflectComponentType;
export 'src/core/view/control_flow.dart' show NonNullInTemplate, TemplateRef, ViewContainerRef;
export 'src/core/view/dynamic_component.dart'
    show Binding, DirectiveWithBindings, createComponent, inputBinding, outputBinding, twoWayBinding;
export 'src/core/view/query.dart'
    show
        QueryList,
        viewChild,
        viewChildren,
        contentChild,
        contentChildren,
        ViewChildFunction,
        ContentChildFunction,
        RequiredQueryError,
        ViewChild,
        ViewChildren,
        ContentChild,
        ContentChildren;
export 'src/core/webmcp/declare_tool.dart' show declareExperimentalWebMcpTool;
export 'src/core/webmcp/provide_tools.dart' show provideExperimentalWebMcpTools;
export 'src/core/webmcp/types.dart';
export 'src/core/zone/ng_zone.dart' show NgZone, NoopNgZone;
export 'src/core/zone/ng_zone_scheduling.dart' show provideZoneChangeDetection, provideZonelessChangeDetection;
export 'src/core/view/view.dart'
    show
        ChangeDetectorRef,
        ViewRef,
        EmbeddedViewRef,
        ElementRef,
        ComponentRef,
        ComponentDef,
        DirectiveDef,
        PipeDef,
        ErrorHandler,
        ExpressionChangedAfterItHasBeenCheckedError,
        isDevMode;
export 'src/core/view/view_errors.dart'
    show ErrorDetails, BoundaryDetails, ViewErrorCallback, ErrorBoundaryWrappedError, BoundaryError;
export 'src/core/sanitization/security.dart';
export 'src/seo/meta.dart';
