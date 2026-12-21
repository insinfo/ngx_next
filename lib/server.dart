/// Server platform: `renderApplication` (SSR/SSG) over a lightweight DOM.
library;

export 'src/platform/server/critical_css.dart';
export 'src/platform/server/dom.dart';
export 'src/platform/server/html_document.dart' show parseDocument;
export 'src/platform/server/platform_state.dart';
export 'src/platform/server/render.dart' hide serverPlatformInjectorProviders, serverPlatformProviders;
export 'src/platform/server/server_dom_adapter.dart';
export 'src/platform/server/server_renderer.dart';
export 'src/platform/hydration.dart';
export 'src/ssr/ng_routes.dart' show IS_DISCOVERING_ROUTES;
export 'src/ssr/route_config.dart'
    show
        PrerenderFallback,
        RenderMode,
        SERVER_ROUTES_CONFIG,
        ServerRenderingFeature,
        ServerRoute,
        ServerRoutesConfig,
        withAppShell,
        withRoutes;
export 'src/ssr/server_application.dart';
