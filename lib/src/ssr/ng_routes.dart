// Port of the extraction of the routes of @angular/ssr
// (angular-cli/packages/angular/ssr/src/routes/ng-routes.ts, 22.3.0): the
// routes of the router configuration of an application, with their render
// mode from the server routes, the redirects resolved and the parameters of
// the prerendered routes from `getPrerenderParams`.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Not ported: the preloads of the lazy routes (`entryPointToBrowserMapping`),
// which only the server engine of @angular/ssr uses.
import 'dart:async';

import '../common/location/location_strategy.dart' show APP_BASE_HREF;
import '../common/location/platform_location.dart' show PlatformLocation;
import '../core/di/injector.dart';
import '../platform/server/html_document.dart' show parseDocument;
import '../platform/server/render.dart' show bootstrapServerApplication;
import '../router/router_library.dart' show Route, Router, loadRouteChildren, releaseBlockingInitialNavigation;
import 'route_config.dart';
import 'route_tree.dart';
import 'server_application.dart';
import 'url.dart';

/// Whether the application is bootstrapped to discover its routes (Angular's
/// `IS_DISCOVERING_ROUTES`, provided in the platform).
const InjectionToken<bool> IS_DISCOVERING_ROUTES = InjectionToken<bool>('IS_DISCOVERING_ROUTES');

final RegExp _catchAll = RegExp(r'\/(\*\*)$');
final RegExp _urlParameter = RegExp(r'(?<!\\):([^/]+)');
final RegExp _invalidPathSegmentChars = RegExp(r'[/\\?#;*%\x00-\x1F\x7F-\x9F]');

/// The redirect status codes.
const Set<int> validRedirectResponseCodes = {301, 302, 303, 307, 308};

class _RouteError {
  _RouteError(this.error);
  final String error;
}

/// The result of [getRoutesFromRouterConfig].
class RouterConfigResult {
  RouterConfigResult({required this.baseHref, required this.routes, required this.errors, this.appShellRoute});

  final String baseHref;
  final List<RouteTreeNodeMetadata> routes;
  final List<String> errors;
  final String? appShellRoute;
}

class _Options {
  _Options({
    required this.baseHref,
    required this.serverConfigRouteTree,
    required this.invokeGetPrerenderParams,
    required this.includePrerenderFallbackRoutes,
  });

  final String baseHref;
  final RouteTree? serverConfigRouteTree;
  final bool invokeGetPrerenderParams;
  final bool includePrerenderFallbackRoutes;
}

Stream<Object> _handleRoute(_Options options,
    {required RouteTreeNodeMetadata metadata,
    required String currentRoutePath,
    required String parentRoute,
    required Route route,
    required Injector parentInjector}) async* {
  try {
    final redirectTo = route.redirectTo;
    final parentRoutes = <String, RouteTreeNodeMetadata>{};
    if (redirectTo is String) {
      final routeSegments = parsePathSegments(joinUrlParts([options.baseHref, currentRoutePath]));
      metadata.redirectTo = _resolveRedirectTo(parentRoute, route, redirectTo, (paramName) {
        for (var i = routeSegments.length - 1; i >= 0; i--) {
          final segment = routeSegments[i];
          if (segment is ParamSegment && segment.name == paramName) return WildcardSegment(i);
        }
        return wildcardSegment;
      });
      metadata.relativeRedirect = redirectTo.startsWith('/') ? null : true;
    }
    if (metadata.renderMode == RenderMode.prerender) {
      await for (final result in _handleSsgRoute(options, route, parentRoute, metadata, parentInjector)) {
        if (result is _RouteError) {
          yield result;
        } else {
          final m = result as RouteTreeNodeMetadata;
          parentRoutes[m.route] = m;
        }
      }
    } else if (redirectTo != null && metadata.status != null && !validRedirectResponseCodes.contains(metadata.status)) {
      yield _RouteError("The '${metadata.status}' status code is not a valid redirect response code. "
          'Please use one of the following redirect response codes: ${validRedirectResponseCodes.join(', ')}.');
    } else {
      parentRoutes[metadata.route] = metadata;
    }

    // Load and process child routes.
    var childRoutes = route.children;
    var childInjector = parentInjector;
    if ((childRoutes == null || childRoutes.isEmpty) && route.loadChildren != null) {
      final routeInjector = route.providers != null
          ? createEnvironmentInjector(
              route.providers!, parentInjector.get<EnvironmentInjector>(EnvironmentInjector), 'Route: ${route.path}')
          : parentInjector;
      final loaded = await loadRouteChildren(route, routeInjector);
      childRoutes = loaded.routes;
      childInjector = loaded.injector ?? routeInjector;
    }
    if (childRoutes == null || childRoutes.isEmpty) {
      for (final m in parentRoutes.values) {
        yield m;
      }
      return;
    }

    // Child routes override the parent routes of the same path.
    final childResults = <Object>[];
    final overridden = <String>{};
    await for (final result in _traverseRoutesConfig(options,
        routes: childRoutes, parentInjector: childInjector, parentRoute: currentRoutePath)) {
      if (result is _RouteError) {
        childResults.add(result);
        continue;
      }
      final m = result as RouteTreeNodeMetadata;
      if (parentRoutes.containsKey(m.route)) {
        if (overridden.add(m.route)) parentRoutes[m.route] = m;
      } else {
        childResults.add(m);
      }
    }
    for (final m in parentRoutes.values) {
      yield m;
    }
    for (final r in childResults) {
      yield r;
    }
  } catch (error) {
    yield _RouteError("Error in handleRoute for '$currentRoutePath': ${_message(error)}");
  }
}

String _message(Object error) => switch (error) {
      StateError(:final message) => message,
      ArgumentError(:final message) => '$message',
      _ => '$error',
    };

Stream<Object> _traverseRoutesConfig(_Options options,
    {required List<Route> routes, required Injector parentInjector, required String parentRoute}) async* {
  final serverConfigRouteTree = options.serverConfigRouteTree;
  for (final route in routes) {
    final matcher = route.matcher;
    final path = route.path ?? (matcher != null ? '**' : '');
    final currentRoutePath = joinUrlParts([parentRoute, path]);
    if (matcher != null && serverConfigRouteTree != null) {
      final matches = [
        for (final m in serverConfigRouteTree.traverse())
          if (m.route.startsWith(currentRoutePath)) m,
      ];
      if (matches.isEmpty) {
        if (serverConfigRouteTree.match(currentRoutePath) case final m?) matches.add(m);
      }
      for (final m in matches) {
        m.presentInClientRouter = true;
        if (m.renderMode == RenderMode.prerender) {
          yield _RouteError("The route '${stripLeadingSlash(currentRoutePath)}' is set for prerendering but has a defined "
              "matcher. Routes with matchers cannot use prerendering. Please specify a different 'renderMode'.");
          continue;
        }
        yield* _handleRoute(options,
            metadata: m.copyWith()..presentInClientRouter = false,
            currentRoutePath: currentRoutePath,
            parentRoute: parentRoute,
            route: route,
            parentInjector: parentInjector);
      }
      if (matches.isEmpty) {
        yield _RouteError("The route '${stripLeadingSlash(currentRoutePath)}' has a defined matcher but does not "
            'match any route in the server routing configuration. Please ensure this route is added to the server '
            'routing configuration.');
      }
      continue;
    }
    RouteTreeNodeMetadata? matched;
    if (serverConfigRouteTree != null) {
      matched = serverConfigRouteTree.match(currentRoutePath);
      if (matched == null) {
        yield _RouteError("The '${stripLeadingSlash(currentRoutePath)}' route does not match any route defined in the "
            'server routing configuration. Please ensure this route is added to the server routing configuration.');
        continue;
      }
      matched.presentInClientRouter = true;
    }
    yield* _handleRoute(options,
        metadata: (matched?.copyWith(route: currentRoutePath) ??
            RouteTreeNodeMetadata(route: currentRoutePath, renderMode: RenderMode.prerender))
          ..presentInClientRouter = false,
        currentRoutePath: currentRoutePath,
        parentRoute: parentRoute,
        route: route,
        parentInjector: parentInjector);
  }
}

Stream<Object> _handleSsgRoute(_Options options, Route route, String parentRoute, RouteTreeNodeMetadata metadata,
    Injector parentInjector) async* {
  if (metadata.renderMode != RenderMode.prerender) {
    throw StateError("'handleSSGRoute' was called for a route which rendering mode is not prerender.");
  }
  final currentRoutePath = metadata.route;
  final fallback = metadata.fallback;
  final getPrerenderParams = metadata.getPrerenderParams;
  final meta = metadata.copyWith()
    ..getPrerenderParams = null
    ..fallback = null;
  final isCatchAllRoute = _catchAll.hasMatch(currentRoutePath);
  if ((isCatchAllRoute && getPrerenderParams == null) || (!isCatchAllRoute && !_urlParameter.hasMatch(currentRoutePath))) {
    // Route has no parameters.
    yield meta.copyWith(route: currentRoutePath);
    return;
  }
  if (options.invokeGetPrerenderParams) {
    if (getPrerenderParams == null) {
      yield _RouteError("The '${stripLeadingSlash(currentRoutePath)}' route uses prerendering and includes parameters, "
          "but 'getPrerenderParams' is missing. Please define 'getPrerenderParams' function for this route in your "
          "server routing configuration or specify a different 'renderMode'.");
      return;
    }
    if (options.serverConfigRouteTree case final tree?) {
      // The catch-all route of this one gets its parameters too.
      final catchAllRoutePath = isCatchAllRoute ? currentRoutePath : joinUrlParts([currentRoutePath, '**']);
      final match = tree.match(catchAllRoutePath);
      if (match != null && match.renderMode == RenderMode.prerender && match.getPrerenderParams == null) {
        tree.insert(
            catchAllRoutePath,
            match.copyWith()
              ..presentInClientRouter = true
              ..getPrerenderParams = getPrerenderParams);
      }
    }
    final redirectTo = route.redirectTo is String ? route.redirectTo as String : null;
    final parameters = await runInInjectionContext(parentInjector, getPrerenderParams);
    try {
      for (final params in parameters) {
        String replace(Match m) => _replaceParameter(params, currentRoutePath, m[0]!);
        final resolved = currentRoutePath.replaceAllMapped(_urlParameterGlobal, replace).replaceAllMapped(_catchAll, replace);
        yield meta.copyWith(
          route: resolved,
          clearRedirect: redirectTo == null,
          redirectTo: redirectTo == null
              ? null
              : _resolveRedirectTo(parentRoute.replaceAllMapped(_urlParameterGlobal, replace), route, redirectTo,
                  (paramName) => StaticSegment(params[paramName] ?? '')),
        );
      }
    } catch (error) {
      yield _RouteError(_message(error));
      return;
    }
  }
  // The fallback of the routes without parameters from getPrerenderParams.
  if (options.includePrerenderFallbackRoutes && (fallback != PrerenderFallback.none || !options.invokeGetPrerenderParams)) {
    yield meta.copyWith(
        route: currentRoutePath,
        renderMode: fallback == PrerenderFallback.client ? RenderMode.client : RenderMode.server);
  }
}

final RegExp _urlParameterGlobal = RegExp(r'(?<!\\):([^/]+)');

/// The value of the parameter of [match] (`:name` or `/**`) in [params].
String _replaceParameter(Map<String, String> params, String currentRoutePath, String match) {
  final isCatchAll = match.endsWith('**');
  final parameterName = isCatchAll ? '**' : match.substring(1);
  final value = params[parameterName];
  if (value == null) {
    throw StateError("The 'getPrerenderParams' function defined for the '${stripLeadingSlash(currentRoutePath)}' route "
        "returned a non-string value for parameter '$parameterName'. Please make sure the 'getPrerenderParams' "
        'function returns values for all parameters specified in this route.');
  }
  final segments = isCatchAll ? (value.isEmpty ? const <String>[] : value.split('/')) : [value];
  if (!segments.every(_isPathSegment)) {
    throw StateError("The 'getPrerenderParams' function defined for the '${stripLeadingSlash(currentRoutePath)}' route "
        "returned an invalid value '$value' for parameter '$parameterName'. Please make sure the value is a valid URL "
        "path${isCatchAll ? '' : ' segment'} without dot segments or reserved characters.");
  }
  return isCatchAll ? '/$value' : value;
}

bool _isPathSegment(String segment) {
  final String decoded;
  try {
    decoded = decodeUriComponent(segment);
  } on FormatException {
    return false;
  }
  return decoded.isNotEmpty &&
      decoded != '.' &&
      decoded != '..' &&
      !decoded.startsWith(':') &&
      !_invalidPathSegmentChars.hasMatch(decoded);
}

/// The target of the redirect [redirectTo] of [route] (under [parentRoute]),
/// with its parameters from [resolveParam].
String _resolveRedirectTo(
    String parentRoute, Route route, String redirectTo, PathSegment Function(String paramName) resolveParam) {
  if (redirectTo.startsWith('/') && (route.matcher != null || !redirectTo.contains('/:'))) return redirectTo;
  final parsed = parseUrl(redirectTo);
  var resolved = parsed.segments;
  if (route.matcher == null && parsed.hasDynamicSegments) {
    final routeSegments = parsePathSegments(route.path ?? '');
    resolved = [
      for (final segment in resolved)
        if (segment is ParamSegment)
          routeSegments.any((s) => s is ParamSegment && s.name == segment.name)
              ? resolveParam(segment.name)
              : throw StateError("Cannot redirect to '$redirectTo'. Cannot find ':${segment.name}'.")
        else
          segment,
    ];
  }
  if (parsed.isAbsolute) return serializePathSegments(resolved) + parsed.rawSuffix;
  final parentSegments = [
    for (final s in parsePathSegments(parentRoute)) s is ParamSegment ? wildcardSegment : s,
  ];
  return serializePathSegments([...parentSegments, ...resolved]);
}

({List<String> errors, RouteTree tree}) _buildServerConfigRouteTree(ServerRoutesConfig config) {
  final serverRoutes = [
    if (config.appShellRoute case final shell?) ServerRoute(path: shell, renderMode: RenderMode.prerender),
    ...config.routes,
  ];
  final tree = RouteTree();
  final errors = <String>[];
  for (final r in serverRoutes) {
    if (r.path.startsWith('/')) {
      errors.add("Invalid '${r.path}' route configuration: the path cannot start with a slash.");
      continue;
    }
    if (r.getPrerenderParams != null && (r.path.contains('/*/') || r.path.endsWith('/*'))) {
      errors.add("Invalid '${r.path}' route configuration: 'getPrerenderParams' cannot be used with a '*' route.");
      continue;
    }
    tree.insert(
        r.path,
        RouteTreeNodeMetadata(
          route: r.path,
          renderMode: r.renderMode,
          headers: r.headers,
          status: r.status,
          fallback: r.fallback,
          getPrerenderParams: r.getPrerenderParams,
        ));
  }
  return (errors: errors, tree: tree);
}

/// The routes of the router configuration of [application], bootstrapped
/// on [document] at the origin of [url] (Angular's
/// `getRoutesFromAngularRouterConfig`).
///
/// [invokeGetPrerenderParams] gives the parameterized routes to prerender
/// their parameters; [includePrerenderFallbackRoutes] adds their fallback
/// routes.
Future<RouterConfigResult> getRoutesFromRouterConfig(ServerApplication application,
    {required String document,
    required Uri url,
    bool invokeGetPrerenderParams = false,
    bool includePrerenderFallbackRoutes = true}) async {
  // The root component is not bootstrapped: no initial navigation.
  final app = await bootstrapServerApplication(parseDocument(document),
      url: '${url.origin}/',
      providers: application.providers,
      platformProviders: [ValueProvider(IS_DISCOVERING_ROUTES, true)]);
  try {
    final injector = app.injector;
    // Angular's router is provided in the root injector: an application
    // without `provideRouter` has a router without routes. Here it has none.
    final router = injector.get<Router?>(Router, optional: true);
    // The blocking initial navigation waits for the root component, which
    // is not bootstrapped (Angular's `afterPreactivation()?.next?.()`).
    if (router != null) releaseBlockingInitialNavigation(injector);
    await app.whenStable();
    final errors = <String>[];
    final rawBaseHref = injector.get<String?>(APP_BASE_HREF, optional: true) ??
        injector.get<PlatformLocation>(PlatformLocation).getBaseHrefFromDOM() ??
        '/';
    final baseHref = Uri.parse('http://localhost/').resolve(rawBaseHref).path;
    final serverRoutesConfig = injector.get<ServerRoutesConfig?>(SERVER_ROUTES_CONFIG, optional: true);
    RouteTree? serverConfigRouteTree;
    if (serverRoutesConfig != null) {
      final result = _buildServerConfigRouteTree(serverRoutesConfig);
      serverConfigRouteTree = result.tree;
      errors.addAll(result.errors);
    }
    if (errors.isNotEmpty) return RouterConfigResult(baseHref: baseHref, routes: const [], errors: errors);

    final routes = <RouteTreeNodeMetadata>[];
    final config = router?.config ?? const <Route>[];
    if (config.isNotEmpty) {
      final options = _Options(
        baseHref: baseHref,
        serverConfigRouteTree: serverConfigRouteTree,
        invokeGetPrerenderParams: invokeGetPrerenderParams,
        includePrerenderFallbackRoutes: includePrerenderFallbackRoutes,
      );
      final seen = <String>{};
      await for (final result
          in _traverseRoutesConfig(options, routes: config, parentInjector: injector, parentRoute: '')) {
        if (result is _RouteError) {
          errors.add(result.error);
          continue;
        }
        final m = result as RouteTreeNodeMetadata;
        if (seen.add(m.route)) routes.add(m);
      }
      // A tick, for the effects of the loaded routes.
      await Future<void>.delayed(Duration.zero);
      if (serverConfigRouteTree != null) {
        for (final m in serverConfigRouteTree.traverse()) {
          if (m.presentInClientRouter || m.route.endsWith('/**')) continue;
          errors.add("The '${stripLeadingSlash(m.route)}' server route does not match any routes defined in the "
              "Angular routing configuration (typically provided as a part of the 'provideRouter' call). Please make "
              'sure that the mentioned server route is present in the Angular routing configuration.');
        }
      }
    } else {
      final root = serverConfigRouteTree?.match('');
      routes.add(root?.copyWith(route: '') ?? RouteTreeNodeMetadata(route: '', renderMode: RenderMode.prerender));
    }
    return RouterConfigResult(
        baseHref: baseHref, routes: routes, errors: errors, appShellRoute: serverRoutesConfig?.appShellRoute);
  } finally {
    app.destroy();
  }
}

/// The routes of [application] in a [RouteTree], under their base href
/// (Angular's `extractRoutesAndCreateRouteTree`).
Future<({RouteTree routeTree, String? appShellRoute, List<String> errors})> extractRoutesAndCreateRouteTree(
    ServerApplication application,
    {required String document,
    required Uri url,
    bool invokeGetPrerenderParams = false,
    bool includePrerenderFallbackRoutes = true}) async {
  final routeTree = RouteTree();
  final result = await getRoutesFromRouterConfig(application,
      document: document,
      url: url,
      invokeGetPrerenderParams: invokeGetPrerenderParams,
      includePrerenderFallbackRoutes: includePrerenderFallbackRoutes);
  for (final m in result.routes) {
    if (m.redirectTo != null) m.redirectTo = joinUrlParts([result.baseHref, m.redirectTo!]);
    routeTree.insert(joinUrlParts([result.baseHref, m.route]), m);
  }
  return (routeTree: routeTree, appShellRoute: result.appShellRoute, errors: result.errors);
}
