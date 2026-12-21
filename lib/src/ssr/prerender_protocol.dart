// The files the build and the prerendering program exchange (see
// prerender.dart). Without dependencies: the command line tool imports it.

/// What the build asks the program for.
class PrerenderRequest {
  PrerenderRequest({
    required this.document,
    this.baseHref = '/',
    this.appShellRoute,
    this.routes = const [],
    this.discoverRoutes = true,
    this.outputMode,
    this.format = 'directory',
    this.origin = 'http://localhost',
  });

  factory PrerenderRequest.fromJson(Map<String, Object?> json) => PrerenderRequest(
        document: json['document']! as String,
        baseHref: json['baseHref'] as String? ?? '/',
        appShellRoute: json['appShellRoute'] as String?,
        routes: (json['routes'] as List? ?? const []).cast<String>(),
        discoverRoutes: json['discoverRoutes'] as bool? ?? true,
        outputMode: json['outputMode'] as String?,
        format: json['format'] as String? ?? 'directory',
        origin: json['origin'] as String? ?? 'http://localhost',
      );

  /// The page the routes are rendered into (`index.server.html`).
  final String document;
  final String baseHref;

  /// `appShell` (the CLI's `shell` route); null without it.
  final String? appShellRoute;

  /// The routes of `prerender.routesFile`.
  final List<String> routes;
  final bool discoverRoutes;

  /// `static`, `server`, or null (`prerender` without `outputMode`).
  final String? outputMode;

  /// `directory` (`/foo` in `foo/index.html`) or `file` (`foo.html`).
  final String format;

  /// The origin of the pages: `http://localhost` (the host the CLI allows),
  /// or that of the server of `ssr.entry`, started for the prerendering.
  final String origin;

  Map<String, Object?> toJson() => {
        'document': document,
        'baseHref': baseHref,
        'appShellRoute': appShellRoute,
        'routes': routes,
        'discoverRoutes': discoverRoutes,
        'outputMode': outputMode,
        'format': format,
        'origin': origin,
      };
}

/// A prerendered page.
class PrerenderedPage {
  PrerenderedPage(this.content, {this.appShellRoute = false});

  final String content;
  final bool appShellRoute;
}

/// The pages of the routes of [request].
class PrerenderResult {
  PrerenderResult(
      {required this.output,
      required this.errors,
      required this.warnings,
      required this.prerenderedRoutes,
      this.routeTree = const []});

  factory PrerenderResult.fromJson(Map<String, Object?> json) => PrerenderResult(
        output: {
          for (final MapEntry(:key, :value) in (json['output']! as Map).cast<String, Map<String, Object?>>().entries)
            key: PrerenderedPage(value['content']! as String, appShellRoute: value['appShellRoute'] as bool? ?? false),
        },
        errors: (json['errors']! as List).cast<String>(),
        warnings: (json['warnings']! as List).cast<String>(),
        prerenderedRoutes: (json['prerenderedRoutes']! as Map).cast<String, Map<String, Object?>>(),
        routeTree: (json['routeTree'] as List? ?? const []).cast<Map<String, Object?>>(),
      );

  /// The pages by their path in the browser output.
  final Map<String, PrerenderedPage> output;
  final List<String> errors;
  final List<String> warnings;

  /// The routes prerendered, with their headers (`prerendered-routes.json`).
  final Map<String, Map<String, Object?>> prerenderedRoutes;

  /// The route tree of the application, serialized (the CLI's
  /// `serializableRouteTreeNode`): the routes of the manifest of the server.
  final List<Map<String, Object?>> routeTree;

  Map<String, Object?> toJson() => {
        'output': {
          for (final MapEntry(:key, :value) in output.entries)
            key: {'content': value.content, 'appShellRoute': value.appShellRoute},
        },
        'errors': errors,
        'warnings': warnings,
        'prerenderedRoutes': prerenderedRoutes,
        'routeTree': routeTree,
      };
}
