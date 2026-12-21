// The prerendering of the application output of `ngx build`: port of the
// Angular CLI's `prerenderPages`, `getAllRoutes`, `renderPages` and
// `generateRedirectStaticPage`
// (angular-cli/packages/angular/build/src/utils/server-rendering/prerender.ts,
// utils.ts, render-worker.ts, routes-extractor-worker.ts, @angular/build
// 22.3.0).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The CLI loads the server bundle in workers; `ngx build` generates a Dart
// program that imports the `server` library of the application and calls
// [runPrerender], which reads the request of the build (a JSON file) and
// writes the pages (another one). The pages are rendered with
// `renderApplication`, at `http://localhost`, the host the CLI allows.
//
// With an output mode and a server entry, the build starts the server of
// `ssr.entry` (the CLI's `launchServer`) and the pages are rendered at its URL
// ([PrerenderRequest.origin]), so that the requests of the application to the
// routes of the server (an API) are answered while the pages are prerendered.
import 'dart:convert';
import 'dart:io';

import '../common/location/platform_location.dart' show PlatformLocation;
import '../common/location/server_platform_location.dart' show ServerPlatformLocation;
import '../core/di/injector.dart';
import '../platform/server/render.dart' show BEFORE_APP_SERIALIZED;
import 'ng_routes.dart';
import 'route_config.dart';
import 'route_tree.dart';
import 'server_application.dart';
import 'prerender_protocol.dart';
import 'url.dart';

export 'prerender_protocol.dart';


/// The program of the prerendering: reads the [PrerenderRequest] of the file
/// `args[0]` and writes the [PrerenderResult] to the file `args[1]`.
Future<void> runPrerender(ServerApplication application, List<String> args) async {
  final request = PrerenderRequest.fromJson(jsonDecode(File(args[0]).readAsStringSync()) as Map<String, Object?>);
  final result = await prerenderPages(application, request);
  File(args[1]).writeAsStringSync(jsonEncode(result.toJson()));
}

/// The CLI's `prerenderPages`.
Future<PrerenderResult> prerenderPages(ServerApplication application, PrerenderRequest request) async {
  final errors = <String>[];
  final warnings = <String>[];
  final static = request.outputMode == 'static';
  ({List<RouteTreeNodeMetadata> routes, String? appShellRoute, List<String> errors}) all;
  try {
    all = await _getAllRoutes(application, request);
  } catch (e, st) {
    all = (routes: const [], appShellRoute: null, errors: ['An error occurred while extracting routes.\n\n$e\n$st']);
  }
  errors.addAll(all.errors);
  final routeTree = [for (final m in all.routes) m.toJson()];
  final forPrerender = <RouteTreeNodeMetadata>[];
  for (final m in all.routes) {
    // Redirects are only prerendered in the static output.
    if (!static && m.redirectTo != null) continue;
    // Catch-all and parameterized routes are not prerendered.
    if (m.route.contains('*')) continue;
    switch (m.renderMode) {
      case RenderMode.prerender:
        forPrerender.add(m);
      case RenderMode.server:
        if (static) {
          errors.add("Route '${m.route}' is configured with server render mode, but the build 'outputMode' is set to 'static'.");
        }
      case RenderMode.client:
        break;
    }
  }
  if (forPrerender.isEmpty || errors.isNotEmpty) {
    return PrerenderResult(
        output: const {}, errors: errors, warnings: warnings, prerenderedRoutes: const {}, routeTree: routeTree);
  }

  final output = await _renderPages(application, request, forPrerender, all.appShellRoute ?? request.appShellRoute, errors);
  final prerenderedRoutes = <String, Map<String, Object?>>{};
  final baseHrefPathname = Uri.parse('${request.origin}/').resolve(request.baseHref).path;
  for (final m in forPrerender) {
    if (output.containsKey(getRouteOutPath(m.route, baseHrefPathname, request.format))) {
      prerenderedRoutes[m.route] = {if (m.headers != null) 'headers': m.headers};
    }
  }
  return PrerenderResult(
      output: output, errors: errors, warnings: warnings, prerenderedRoutes: prerenderedRoutes, routeTree: routeTree);
}

Future<({List<RouteTreeNodeMetadata> routes, String? appShellRoute, List<String> errors})> _getAllRoutes(
    ServerApplication application, PrerenderRequest request) async {
  final routes = <RouteTreeNodeMetadata>[];
  String? appShellRoute;
  if (request.appShellRoute case final shell?) {
    appShellRoute = joinUrlParts([request.baseHref, shell]);
    routes.add(RouteTreeNodeMetadata(route: appShellRoute, renderMode: RenderMode.prerender));
  }
  for (final route in request.routes) {
    routes.add(RouteTreeNodeMetadata(route: joinUrlParts([request.baseHref, route.trim()]), renderMode: RenderMode.prerender));
  }
  if (!request.discoverRoutes) return (routes: routes, appShellRoute: appShellRoute, errors: const <String>[]);

  final extracted = await extractRoutesAndCreateRouteTree(application,
      document: request.document,
      url: Uri.parse(request.origin),
      invokeGetPrerenderParams: request.outputMode != null,
      // The fallback routes only matter to a server (`outputMode: "server"`).
      includePrerenderFallbackRoutes: request.outputMode == 'server');
  final tree = extracted.routeTree.traverse().toList();
  if (routes.isEmpty) return (routes: tree, appShellRoute: extracted.appShellRoute, errors: extracted.errors);
  final unique = <String, RouteTreeNodeMetadata>{};
  for (final m in [...routes, ...tree]) {
    unique.putIfAbsent(m.route, () => m);
  }
  return (routes: unique.values.toList(), appShellRoute: appShellRoute, errors: extracted.errors);
}

Future<Map<String, PrerenderedPage>> _renderPages(ServerApplication application, PrerenderRequest request,
    List<RouteTreeNodeMetadata> routes, String? appShellRoute, List<String> errors) async {
  final output = <String, PrerenderedPage>{};
  final baseHrefPathname = Uri.parse('${request.origin}/').resolve(request.baseHref).path;
  final appShellWithoutBaseHref =
      appShellRoute == null ? null : addLeadingSlash(getRouteWithoutBaseHref(appShellRoute, baseHrefPathname));
  for (final m in routes) {
    final outPath = getRouteOutPath(m.route, baseHrefPathname, request.format);
    if (m.redirectTo case final redirectTo?) {
      output[outPath] = PrerenderedPage(generateRedirectStaticPage(redirectTo));
      continue;
    }
    try {
      String? redirect;
      final content = await application.render(
        document: request.document,
        url: '${request.origin}${m.route}',
        allowedHosts: [Uri.parse(request.origin).host],
        // A prerendered page (`ng-server-context="ssg"`, as the server
        // application of the CLI's prerendering renders it).
        serverContext: 'ssg',
        providers: [
          // The URL of the page after the redirects of the router: a redirect
          // page (the Location of the response of the CLI's server app).
          FactoryProvider(
              BEFORE_APP_SERIALIZED,
              () => () {
                    final location = inject<PlatformLocation>(PlatformLocation);
                    // As the server application compares them, without the
                    // trailing slash of the path (`/fr` is `/fr/`, the page
                    // of a base href).
                    if (location is ServerPlatformLocation &&
                        _withoutTrailingSlash(location.url) != _withoutTrailingSlash(location.requestedUrl)) {
                      redirect = location.url;
                    }
                  },
              multi: true),
        ],
      );
      output[outPath] = PrerenderedPage(redirect == null ? content : generateRedirectStaticPage(redirect!),
          appShellRoute: appShellWithoutBaseHref == getRouteWithoutBaseHref(m.route, baseHrefPathname));
    } catch (e, st) {
      errors.add("An error occurred while prerendering route '${m.route}'.\n\n$e\n$st");
    }
  }
  return output;
}

/// [url] (path, query and fragment) without the trailing slash of its path.
String _withoutTrailingSlash(String url) {
  final end = url.indexOf(RegExp('[?#]'));
  final path = end < 0 ? url : url.substring(0, end);
  final rest = end < 0 ? '' : url.substring(end);
  return '${path.length > 1 && path.endsWith('/') ? path.substring(0, path.length - 1) : path}$rest';
}

/// [route] without the path of the base href.
String getRouteWithoutBaseHref(String route, String baseHrefPathname) => addTrailingSlash(route).startsWith(baseHrefPathname)
    ? addLeadingSlash(route.substring(baseHrefPathname.length < route.length ? baseHrefPathname.length : route.length))
    : route;

/// The path of the page of [route] in the browser output.
String getRouteOutPath(String route, String baseHrefPathname, String format) {
  final withoutBaseHref = getRouteWithoutBaseHref(route, baseHrefPathname);
  if (format == 'file' && withoutBaseHref != '/') return stripLeadingSlash('$withoutBaseHref.html');
  final joined = withoutBaseHref.endsWith('/') ? '${withoutBaseHref}index.html' : '$withoutBaseHref/index.html';
  return stripLeadingSlash(joined);
}

const Map<String, String> _htmlEscape = {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'};

/// A page that redirects to [url] with a meta refresh, and a link.
String generateRedirectStaticPage(String url) {
  final escaped = url.replaceAllMapped(RegExp('[&<>"\']'), (m) => _htmlEscape[m[0]]!);
  return '''
<!DOCTYPE html>
<html>
  <head>
    <meta charset="utf-8">
    <title>Redirecting</title>
    <meta http-equiv="refresh" content="0; url=$escaped">
  </head>
  <body>
    <pre>Redirecting to <a href="$escaped">$escaped</a></pre>
  </body>
</html>''';
}
