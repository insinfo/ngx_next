// Server-side rendering support: exposes the URL the router ended on so a
// server can answer with an HTTP redirect (Angular SSR's `redirectTo`
// handling of `AngularServerApp`).
part of 'router_library.dart';

/// The routing outcome of a server-side rendered request.
class ServerRoutingResult {
  const ServerRoutingResult(this.requestedUrl, this.finalUrl);

  /// Path, query and fragment of the requested URL (`INITIAL_URL`).
  final String requestedUrl;

  /// Path, query and fragment of the URL after the router's redirects
  /// (`redirectTo`, guards returning a [UrlTree] / [RedirectCommand]).
  final String finalUrl;

  /// Whether the router redirected the request: the server should answer
  /// with an HTTP redirect to [finalUrl] instead of the rendered page.
  bool get isRedirect => requestedUrl != finalUrl;

  @override
  String toString() => 'ServerRoutingResult($requestedUrl -> $finalUrl)';
}

/// Reports the [ServerRoutingResult] of a server render to [onResult],
/// right before the page is serialized (when the application is stable,
/// so after the initial navigation and its redirects).
///
/// Only has an effect when the [PlatformLocation] is a
/// [ServerPlatformLocation] (the default outside of browsers).
RouterFeature withServerRoutingResult(void Function(ServerRoutingResult result) onResult) =>
    RouterFeature(RouterFeatureKind.serverRoutingResultFeature, <Object>[
      FactoryProvider(
          BEFORE_APP_SERIALIZED,
          () => () {
                final location = inject<PlatformLocation>(PlatformLocation);
                if (location is ServerPlatformLocation) {
                  onResult(ServerRoutingResult(location.requestedUrl, location.url));
                }
              },
          multi: true),
    ]);
