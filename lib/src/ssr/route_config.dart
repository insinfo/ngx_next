// Port of the server routes of @angular/ssr
// (angular-cli/packages/angular/ssr/src/routes/route-config.ts, 22.3.0):
// how each route of the application is rendered, and the application shell.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The server routes go to `provideServerRendering` (in
// `platform/server/render.dart`, which is that of @angular/platform-server
// and of @angular/ssr together):
//
//   provideServerRendering(features: [withRoutes(serverRoutes)])
//
// TODO(ssr): `RenderMode.server` and `PrerenderFallback.server` need the server
// engine of @angular/ssr (`outputMode: "server"`), which is not ported: the
// application output only prerenders.
import '../core/di/injector.dart';
import '../core/view/view.dart' show ComponentDef;
import '../router/router_library.dart' show ROUTES, Route;

/// The name of the route of the application shell.
const String appShellRoute = 'ng-app-shell';

/// How a route is rendered.
enum RenderMode {
  /// On the server, for each request.
  server,

  /// In the browser.
  client,

  /// At build time.
  prerender,
}

/// How the parameterized routes of [RenderMode.prerender] that
/// `getPrerenderParams` did not give are rendered.
enum PrerenderFallback { server, client, none }

/// The rendering of the routes that match [path] (Angular's `ServerRoute`
/// union, as one class).
class ServerRoute {
  const ServerRoute({
    required this.path,
    required this.renderMode,
    this.headers,
    this.status,
    this.fallback,
    this.getPrerenderParams,
  });

  /// A path of the router configuration, without a leading slash: `:name`
  /// for a parameter, `*` for any segment, `**` for the rest of the path.
  final String path;
  final RenderMode renderMode;

  /// The headers of the responses (of the prerendered pages: in
  /// `prerendered-routes.json`, for the host).
  final Map<String, String>? headers;

  /// The status of the responses ([RenderMode.client] and
  /// [RenderMode.server]).
  final int? status;

  /// [RenderMode.prerender] with [getPrerenderParams].
  final PrerenderFallback? fallback;

  /// The values of the parameters of the routes to prerender
  /// ([RenderMode.prerender]); runs in the injection context of the route.
  final Future<List<Map<String, String>>> Function()? getPrerenderParams;
}

/// The server routes, and the route of the application shell.
class ServerRoutesConfig {
  ServerRoutesConfig(this.routes);

  final List<ServerRoute> routes;
  String? appShellRoute;
}

const InjectionToken<ServerRoutesConfig> SERVER_ROUTES_CONFIG = InjectionToken<ServerRoutesConfig>('SERVER_ROUTES_CONFIG');

/// A feature of `provideServerRendering`.
class ServerRenderingFeature {
  const ServerRenderingFeature._(this.kind, this.providers);

  final ServerRenderingFeatureKind kind;
  final List<Object> providers;
}

enum ServerRenderingFeatureKind { appShell, serverRoutes }

/// The server routes of the application: how each route is rendered.
ServerRenderingFeature withRoutes(List<ServerRoute> routes) => ServerRenderingFeature._(
      ServerRenderingFeatureKind.serverRoutes,
      [ValueProvider(SERVER_ROUTES_CONFIG, ServerRoutesConfig(routes))],
    );

/// The application shell: the route [appShellRoute] renders [component],
/// and the build prerenders it as the page of the routes it does not
/// prerender (needs [withRoutes]).
ServerRenderingFeature withAppShell(ComponentDef<Object?> component) =>
    ServerRenderingFeature._(ServerRenderingFeatureKind.appShell, [
      ValueProvider(ROUTES, [Route(path: appShellRoute, component: component)], multi: true),
      provideEnvironmentInitializer(() {
        inject<ServerRoutesConfig>(SERVER_ROUTES_CONFIG).appShellRoute = appShellRoute;
      }),
    ]);

/// The providers of [features], checked as `provideServerRendering` does.
List<Object> serverRenderingFeatureProviders(List<ServerRenderingFeature> features) {
  var hasAppShell = false;
  var hasServerRoutes = false;
  final providers = <Object>[];
  for (final feature in features) {
    hasAppShell = hasAppShell || feature.kind == ServerRenderingFeatureKind.appShell;
    hasServerRoutes = hasServerRoutes || feature.kind == ServerRenderingFeatureKind.serverRoutes;
    providers.addAll(feature.providers);
  }
  if (!hasServerRoutes && hasAppShell) {
    throw StateError("Configuration error: found 'withAppShell()' without 'withRoutes()' in the same call to "
        "'provideServerRendering()'. The 'withAppShell()' function requires 'withRoutes()' to be used.");
  }
  return providers;
}
