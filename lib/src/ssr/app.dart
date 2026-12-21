// Port of the server application of @angular/ssr
// (angular-cli/packages/angular/ssr/src/app.ts, src/routes/router.ts,
// src/utils/ng.ts, 22.3.0): the response to a request, by the route it
// matches: a redirect, a prerendered page, the client page, or the page
// rendered on the server.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import 'dart:async';
import 'dart:convert';

import '../common/i18n/locale_data.dart' show LOCALE_ID;
import '../common/location/location_strategy.dart' show APP_BASE_HREF;
import '../common/location/platform_location.dart' show PlatformLocation;
import '../common/util/console.dart';
import '../core/application_ref.dart';
import '../core/di/injector.dart';
import '../core/platform.dart' show PlatformRef;
import '../core/platform_tokens.dart';
import '../platform/server/critical_css.dart';
import '../platform/server/dom.dart' show SDocument;
import '../platform/server/html_document.dart' show parseDocument;
import '../platform/server/render.dart' show SERVER_CONTEXT, bootstrapServerApplication, renderInternal;
import '../router/router_library.dart' show ActivatedRoute, Router;
import 'engine_support.dart';
import 'fetch.dart';
import 'ng_routes.dart';
import 'route_config.dart';
import 'route_tree.dart';
import 'server_application.dart';
import 'url.dart';
import 'validation.dart';

/// URLs that are not those of the application (Chrome's DevTools asks for
/// the second).
const Set<String> _wellKnownNonAngularUrls = {'/favicon.ico', '/.well-known/appspecific/com.chrome.devtools.json'};

/// The `ng-server-context` of each render mode.
const Map<RenderMode, String> _serverContextValue = {
  RenderMode.prerender: 'ssg',
  RenderMode.server: 'ssr',
  RenderMode.client: '',
};

/// Matches the requests with the routes of the application (Angular's
/// `ServerRouter`).
class ServerRouter {
  ServerRouter._(this._routeTree);

  final RouteTree _routeTree;
  static Future<ServerRouter>? _extraction;

  /// The router of [manifest]: its routes, or else those of the application
  /// (extracted once, at [url]).
  static Future<ServerRouter> from(AngularAppManifest manifest, Uri url) {
    if (manifest.routes case final routes?) return Future.value(ServerRouter._(RouteTree.fromObject(routes)));
    // One extraction at a time: concurrent requests share it.
    final pending = _extraction;
    if (pending != null) return pending;
    final extraction = _extract(manifest, url);
    _extraction = extraction;
    extraction.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_extraction, extraction)) _extraction = null;
    });
    return extraction;
  }

  static Future<ServerRouter> _extract(AngularAppManifest manifest, Uri url) async {
    final application = await manifest.bootstrap();
    final document = await ServerAssets(manifest).getIndexServerHtml().text();
    final result = await extractRoutesAndCreateRouteTree(application, document: document, url: url);
    if (result.errors.isNotEmpty) {
      throw StateError('Error(s) occurred while extracting routes:\n${result.errors.map((e) => '- $e').join('\n')}');
    }
    return ServerRouter._(result.routeTree);
  }

  /// The route of [url] (without `/index.html` and matrix parameters).
  RouteTreeNodeMetadata? match(Uri url) => _routeTree.match(stripMatrixParams(stripIndexHtmlFromUrl(url).path));
}

/// The options of an [AngularServerApp].
class AngularServerAppOptions {
  const AngularServerAppOptions({this.allowStaticRouteRender = false, this.hooks});

  /// Whether the routes of [RenderMode.prerender] are rendered too (by the
  /// prerendering of the build).
  final bool allowStaticRouteRender;
  final Hooks? hooks;
}

/// The server application of a locale (Angular's `AngularServerApp`).
class AngularServerApp {
  AngularServerApp([AngularServerAppOptions options = const AngularServerAppOptions()])
      : _allowStaticRouteRender = options.allowStaticRouteRender,
        hooks = options.hooks ?? Hooks();

  final bool _allowStaticRouteRender;
  final Hooks hooks;
  final AngularAppManifest _manifest = getAngularAppManifest();
  late final ServerAssets _assets = ServerAssets(_manifest);
  ServerRouter? _router;
  CriticalCss? _criticalCss;
  ServerApplication? _bootstrap;

  /// The response to [request], or null when the application has no route
  /// for it (the server then answers otherwise, a 404 or its static files).
  /// [requestContext] is the `REQUEST_CONTEXT` of the render.
  Future<Response?> handle(Request request, [Object? requestContext]) async {
    final url = request.url;
    if (_wellKnownNonAngularUrls.contains(url.path)) return null;
    final router = _router ??= await ServerRouter.from(_manifest, url);
    final matchedRoute = router.match(url);
    if (matchedRoute == null) return null;
    final redirectTo = matchedRoute.redirectTo;
    if (redirectTo != null) {
      final relative = matchedRoute.relativeRedirect ?? false;
      final location = joinUrlParts([
        getFirstHeaderValue(request.headers.get('X-Forwarded-Prefix')) ?? '',
        buildUrlWithParams(redirectTo, url.path, relative ? null : _search(url)),
      ]);
      return createRedirectResponse(
          relative ? location + _search(url) : location, matchedRoute.status, matchedRoute.headers);
    }
    if (matchedRoute.renderMode == RenderMode.prerender) {
      final response = await _handleServe(request, matchedRoute);
      if (response != null) return response;
    }
    return promiseWithAbort(_handleRendering(request, matchedRoute, requestContext), request.signal, 'Request for: $url');
  }

  /// The prerendered page of [matchedRoute], if the build wrote it.
  Future<Response?> _handleServe(Request request, RouteTreeNodeMetadata matchedRoute) async {
    if (matchedRoute.renderMode != RenderMode.prerender) return null;
    if (request.method != 'GET' && request.method != 'HEAD') return null;
    final assetPath = _buildServerAssetPathFromRequest(request);
    if (!_assets.hasServerAsset(assetPath)) return null;
    final asset = _assets.getServerAsset(assetPath);
    final etag = '"${asset.hash}"';
    if (request.headers.get('if-none-match') == etag) {
      return Response(null, const ResponseOptions(status: 304, statusText: 'Not Modified'));
    }
    final headers = Headers({
      'Content-Length': '${asset.size}',
      'ETag': etag,
      'Content-Type': 'text/html;charset=UTF-8',
      if (_manifest.locale case final locale?) 'Content-Language': locale,
    });
    matchedRoute.headers?.forEach(headers.set);
    return Response(await asset.text(), ResponseOptions(headers: headers));
  }

  Future<Response?> _handleRendering(Request request, RouteTreeNodeMetadata matchedRoute, Object? requestContext) async {
    final renderMode = matchedRoute.renderMode;
    if (!_allowStaticRouteRender && renderMode == RenderMode.prerender) return null;
    final url = request.url;
    final platformProviders = <Object>[];
    final responseInit = ResponseInit(status: matchedRoute.status, headers: {
      'Content-Type': 'text/html;charset=UTF-8',
      if (_manifest.locale case final locale?) 'Content-Language': locale,
      ...?matchedRoute.headers,
    });
    if (renderMode == RenderMode.server) {
      platformProviders.addAll([
        ValueProvider(REQUEST, request),
        ValueProvider(REQUEST_CONTEXT, requestContext),
        ValueProvider(RESPONSE_INIT, responseInit),
      ]);
    } else if (renderMode == RenderMode.client) {
      var html = await _assets.getServerAsset('index.csr.html').text();
      html = await _runTransformsOnHtml(html, url, matchedRoute);
      return Response(html, _options(responseInit));
    }
    if (_manifest.locale case final locale?) platformProviders.add(ValueProvider(LOCALE_ID, locale));
    final application = _bootstrap ??= await _manifest.bootstrap();
    var html = await _assets.getIndexServerHtml().text();
    html = await _runTransformsOnHtml(html, url, matchedRoute);
    final result = await renderAngular(html, application, url, platformProviders, _serverContextValue[renderMode]!,
        signal: request.signal, request: request);
    if (result.hasNavigationError) return null;
    if (result.redirectTo case final redirectTo?) {
      return createRedirectResponse(redirectTo, responseInit.status, Headers(responseInit.headers));
    }
    if (renderMode == RenderMode.prerender) {
      final rendered = await result.content!();
      return Response(_inlineCriticalCss(rendered), _options(responseInit));
    }
    // The page is rendered when the response is read; cancelling it destroys
    // the application.
    late final StreamController<List<int>> controller;
    controller = StreamController<List<int>>(
      onListen: () async {
        try {
          final rendered = _inlineCriticalCss(await result.content!());
          controller.add(utf8.encode(rendered));
          await controller.close();
        } catch (error, stackTrace) {
          await result.destroy!();
          controller.addError(error, stackTrace);
          await controller.close();
        }
      },
      onCancel: () => result.destroy!(),
    );
    return Response(controller.stream, _options(responseInit));
  }

  static ResponseOptions _options(ResponseInit init) =>
      ResponseOptions(status: init.status ?? 200, statusText: init.statusText ?? '', headers: Headers(init.headers));

  String _inlineCriticalCss(String html) {
    final stylesheets = _manifest.criticalCssStylesheets;
    if (stylesheets == null || stylesheets.isEmpty) return html;
    try {
      _criticalCss ??= CriticalCss(stylesheets, onWarning: consoleWarn);
      return _criticalCss!.inline(html, nonce: _manifest.nonce);
    } catch (error) {
      consoleError('An error occurred while inlining critical CSS. $error');
      return html;
    }
  }

  /// The path of the prerendered page of the URL of [request] in the assets.
  String _buildServerAssetPathFromRequest(Request request) {
    var assetPath = request.url.path;
    try {
      assetPath = decodeUriComponent(assetPath);
    } on FormatException {
      // Not percent-encoded: as it is.
    }
    if (!assetPath.endsWith('/index.html')) assetPath = joinUrlParts([assetPath, 'index.html']);
    var baseHref = _manifest.baseHref;
    try {
      baseHref = decodeUriComponent(baseHref);
    } on FormatException {
      // As it is.
    }
    if (baseHref.length > 1 && assetPath.startsWith(baseHref)) assetPath = assetPath.substring(baseHref.length);
    return stripLeadingSlash(assetPath);
  }

  Future<String> _runTransformsOnHtml(String html, Uri url, RouteTreeNodeMetadata route) async {
    if (hooks.has('html:transform:pre')) html = await hooks.run('html:transform:pre', (url: url, html: html));
    final preload = route.preload;
    if (preload != null && preload.isNotEmpty) html = _appendPreloadHintsToHtml(html, preload);
    return html;
  }
}

String _search(Uri url) => url.hasQuery ? '?${url.query}' : '';

String _appendPreloadHintsToHtml(String html, List<String> preload) {
  final bodyClose = html.lastIndexOf('</body>');
  if (bodyClose == -1) return html;
  return [
    html.substring(0, bodyClose),
    for (final href in preload) '<link rel="modulepreload" href="$href">',
    html.substring(bodyClose),
  ].join('\n');
}

AngularServerApp? _angularServerApp;

/// The server application of the manifest (one per process).
AngularServerApp getOrCreateAngularServerApp([AngularServerAppOptions? options]) =>
    _angularServerApp ??= AngularServerApp(options ?? const AngularServerAppOptions());

/// Forgets the server application (for tests and development).
void destroyAngularServerApp() => _angularServerApp = null;

/// The result of [renderAngular].
class RenderResult {
  RenderResult({required this.hasNavigationError, this.redirectTo, this.content, this.destroy});

  final bool hasNavigationError;

  /// The URL the router ended on, when it is not the one requested.
  final String? redirectTo;

  /// The page (once).
  final Future<String> Function()? content;

  /// Destroys the application.
  final Future<void> Function()? destroy;
}

/// Renders [url] of [application] into [html] (port of `renderAngular`):
/// the application is bootstrapped and stable, its router tells whether it
/// redirected or failed to navigate, and [RenderResult.content] serializes
/// the page. An abort of [signal] destroys the application.
Future<RenderResult> renderAngular(String html, ServerApplication application, Uri url, List<Object> platformProviders,
    String serverContext,
    {AbortSignal? signal, Request? request}) async {
  if (signal != null && signal.aborted) return RenderResult(hasNavigationError: true);
  final urlToRender = stripIndexHtmlFromUrl(url);
  final SDocument document = parseDocument(html);
  String? redirectTo;
  var hasNavigationError = true;
  Future<void>? destroyFuture;
  Completer<String>? contentCompleter;
  ApplicationRef? applicationRef;
  Timer? renderTimer;
  late void Function() abortHandler;

  Future<void> destroy() {
    final pending = contentCompleter;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(AbortError('Request for: $url was aborted.${signal?.reason != null ? '\n${signal!.reason}' : ''}'));
    }
    contentCompleter = null;
    return destroyFuture ??= () {
      renderTimer?.cancel();
      signal?.removeListener(abortHandler);
      return _asyncDestroyPlatform(applicationRef);
    }();
  }

  abortHandler = () => unawaited(destroy());
  try {
    signal?.addListener(abortHandler);
    final app = applicationRef = await bootstrapServerApplication(
      document,
      url: urlToRender.toString(),
      platformProviders: platformProviders,
      providers: [ValueProvider(SERVER_CONTEXT, serverContext), ...application.providers],
      onInitialized: (app) => app.bootstrap(application.root),
    );
    if (app.destroyed || (signal?.aborted ?? false)) return RenderResult(hasNavigationError: true);
    // In Angular, the destruction of the application ends `whenStable()`
    // (`PendingTasksInternal.ngOnDestroy` clears the tasks). ngx's pending
    // tasks are not cleared when the application is destroyed: the
    // destruction ends the wait here.
    // TODO(ngx): clear the pending tasks of a destroyed application in core
    // (PendingTasksInternal), then wait on `whenStable()` alone.
    final destroyed = Completer<void>();
    app.onDestroy(() {
      if (!destroyed.isCompleted) destroyed.complete();
    });
    await Future.any([app.whenStable(), destroyed.future]);
    if (app.destroyed || (signal?.aborted ?? false)) return RenderResult(hasNavigationError: true);
    final injector = app.injector;
    final routerIsProvided = injector.get<ActivatedRoute?>(ActivatedRoute, optional: true) != null;
    if (!routerIsProvided) {
      hasNavigationError = false;
    } else {
      final router = injector.get<Router>(Router);
      if (router.lastSuccessfulNavigation()?.finalUrl != null) {
        final requestPrefix = injector.get<String?>(APP_BASE_HREF, optional: true) ??
            getFirstHeaderValue(request?.headers.get('X-Forwarded-Prefix'));
        final location = injector.get<PlatformLocation>(PlatformLocation);
        final finalUrl = _constructSerializedUrl(router, location.pathname, location.search, location.hash, requestPrefix);
        final urlToRenderString = _constructSerializedUrl(
            router, urlToRender.path, _search(urlToRender), urlToRender.hasFragment ? '#${urlToRender.fragment}' : '', requestPrefix);
        if (urlToRenderString != finalUrl) redirectTo = '${location.pathname}${location.search}${location.hash}';
        hasNavigationError = false;
      }
    }
    return RenderResult(
      hasNavigationError: hasNavigationError,
      redirectTo: redirectTo,
      destroy: destroy,
      content: () {
        final completer = contentCompleter = Completer<String>();
        renderTimer = Timer(Duration.zero, () {
          if (app.destroyed || (signal?.aborted ?? false)) {
            unawaited(destroy());
            return;
          }
          renderInternal(app, document).then((page) {
            if (!completer.isCompleted) completer.complete(page);
          }, onError: (Object e, StackTrace st) {
            if (!completer.isCompleted) completer.completeError(e, st);
          }).whenComplete(() {
            if (identical(contentCompleter, completer)) contentCompleter = null;
            unawaited(destroy());
          });
        });
        return completer.future;
      },
    );
  } finally {
    if (hasNavigationError || redirectTo != null) unawaited(destroy());
  }
}

/// Destroys the platform of [app] in a macrotask.
Future<void> _asyncDestroyPlatform(ApplicationRef? app) {
  if (app == null || app.destroyed) return Future.value();
  return Future<void>.delayed(Duration.zero, () {
    final platform = app.injector.get<PlatformRef?>(PlatformRef, optional: true);
    if (platform != null && !platform.destroyed) {
      platform.destroy();
    } else if (!app.destroyed) {
      app.destroy();
    }
  });
}

String _constructSerializedUrl(Router router, String pathname, String search, String hash, String? prefix) {
  final parts = <String>[];
  if (prefix != null && prefix.isNotEmpty && !addTrailingSlash(pathname).startsWith(addTrailingSlash(prefix))) {
    parts.add(joinUrlParts([prefix, pathname]));
  } else {
    parts.add(stripTrailingSlash(pathname));
  }
  parts
    ..add(search)
    ..add(hash);
  return router.serializeUrl(router.parseUrl(parts.join()));
}
