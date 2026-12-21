/// The server engine of `@angular/ssr`: answers the requests of a server
/// with the server application of the build (`"outputMode": "server"`), by
/// the render mode of their route, with the protection of `allowedHosts`.
///
/// The engine works with requests and responses of its own ([Request],
/// [Response], [Headers], as the Fetch API); `package:ngx_next/ssr_io.dart`
/// adapts those of `dart:io` (`AngularIoAppEngine`).
library;

export 'src/ssr/app.dart' show AngularServerApp, AngularServerAppOptions;
export 'src/ssr/app_engine.dart' show AngularAppEngine, AngularAppEngineOptions;
export 'src/ssr/engine_support.dart' show HtmlTransformContext, HtmlTransformHandler, Hooks;
export 'src/ssr/fetch.dart' show AbortController, AbortError, AbortSignal, Headers, Request, Response, ResponseOptions;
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
