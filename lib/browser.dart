/// Browser platform: `bootstrapApplication`, DOM renderer (package:web).
library;

export 'src/platform/browser/bootstrap.dart'
    hide
        browserPlatformInjector,
        browserPlatformInjectorProviders,
        browserPlatformProviders,
        requestAnimationFrameScheduler;
export 'src/platform/browser/browser_dom_adapter.dart';
export 'src/platform/browser/debug_tools.dart'
    show AngularProfiler, ChangeDetectionPerfRecord, disableDebugTools, enableDebugTools;
export 'src/platform/browser/dom_renderer.dart' show DomRenderer, BrowserDomEvent;
export 'src/platform/browser/global_error_listeners.dart';
export 'src/platform/browser/testability.dart';
export 'src/platform/hydration.dart';
