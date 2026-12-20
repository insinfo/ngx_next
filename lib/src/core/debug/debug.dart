/// Dev-mode debugging utilities of the ngx runtime (Angular's `ng` global
/// utilities, profiler hooks and DI/signal debug APIs).
///
/// Everything here works in dev mode only; release builds
/// (`-Dngx.prod=true`) do not record the data these functions read.
library;

export 'class_debug_info.dart';
export 'control_flow.dart';
export 'debug_node.dart';
export 'debug_registry.dart'
    show
        DebugElementContext,
        DebugHydrationInfo,
        DebugHydrationStatus,
        DebugListener,
        debugNodeAdapter,
        debugContextOf,
        debugLiveComponents,
        debugApplications,
        debugComponentRefOf,
        debugInjectorOfInstance,
        debugTokenOfInstance,
        debugDirectiveDefOf,
        debugClassNameOfToken,
        debugOwningViewOfNode,
        debugInjectorOfNode,
        debugComponentOfView,
        debugViewContext,
        refreshDebugMarkers;
export 'discovery_utils.dart';
export 'framework_injector_profiler.dart';
export 'global_utils.dart';
export 'injector_discovery_utils.dart';
export 'injector_profiler.dart';
export 'profiler.dart';
export 'signal_debug.dart';
