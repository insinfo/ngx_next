// Port of angular/packages/common/http/src/provider.ts.
import '../../core/di/injector.dart';
import '../location/injectables.dart' show ensureLocationInjectables;
import 'backend.dart';
import 'client.dart';
import 'interceptor.dart';
import 'jsonp.dart';
import 'platform/platform.dart' as platform;
import 'util.dart';
import 'xsrf.dart';

/// Identifies a particular kind of [HttpFeature].
enum HttpFeatureKind {
  interceptors,
  legacyInterceptors,
  customXsrfConfiguration,
  noXsrfProtection,
  jsonpSupport,
  requestsMadeViaParent,
  fetch,
  xhr,
}

/// A feature for use when configuring [provideHttpClient].
final class HttpFeature {
  const HttpFeature._(this.kind, this.providers);

  final HttpFeatureKind kind;

  /// The providers of the feature (Angular's `ɵproviders`).
  final List<Object> providers;
}

/// Configures `HttpClient` to be available for injection.
///
/// By default the platform backend is used: `fetch` in the browser (Angular
/// 22's default `FetchBackend`) and `dart:io` on the server, with XSRF
/// protection of outgoing requests. Additional configuration is provided by
/// [features]:
///
/// ```dart
/// providers: [
///   provideHttpClient([withInterceptors([authInterceptor]), withXsrfConfiguration(cookieName: 'CSRF')]),
/// ]
/// ```
///
/// The default backend is selected with a conditional import (see
/// `platform/platform.dart`), so one configuration works for both the
/// browser and the server build of an application.
EnvironmentProviders provideHttpClient([List<HttpFeature> features = const []]) {
  // The XSRF interceptor reads the page URL from PlatformLocation.
  ensureLocationInjectables();
  if (ngDevModeEnabled) {
    final featureKinds = {for (final f in features) f.kind};
    if (featureKinds.contains(HttpFeatureKind.noXsrfProtection) &&
        featureKinds.contains(HttpFeatureKind.customXsrfConfiguration)) {
      throw StateError('Configuration error: found both withXsrfConfiguration() and withNoXsrfProtection() in '
          'the same call to provideHttpClient(), which is a contradiction.');
    }
    final hasBackendOverride =
        featureKinds.contains(HttpFeatureKind.fetch) || featureKinds.contains(HttpFeatureKind.xhr);
    if (featureKinds.contains(HttpFeatureKind.requestsMadeViaParent) && hasBackendOverride) {
      throw StateError('Configuration error: withRequestsMadeViaParent() cannot be combined with withFetch() or '
          'withXhr() in the same call to provideHttpClient().');
    }
  }

  return EnvironmentProviders([
    FactoryProvider(HttpClient, () => HttpClient(inject<HttpHandler>(HttpHandler))),
    ...platform.defaultBackendProviders(),
    const ClassProvider(HttpInterceptorHandler, HttpInterceptorHandler.new),
    const ExistingProvider(HttpHandler, HttpInterceptorHandler),
    const ValueProvider(HTTP_INTERCEPTOR_FNS, xsrfInterceptorFn, multi: true),
    for (final feature in features) ...feature.providers,
  ]);
}

/// Adds functional HTTP interceptors to the `HttpClient` configuration.
/// They run in order, in the injection context of the injector that
/// provided them.
HttpFeature withInterceptors(List<HttpInterceptorFn> interceptorFns) {
  return HttpFeature._(HttpFeatureKind.interceptors, [
    for (final fn in interceptorFns) ValueProvider(HTTP_INTERCEPTOR_FNS, fn, multi: true),
  ]);
}

// ignore: constant_identifier_names
const InjectionToken<HttpInterceptorFn> _LEGACY_INTERCEPTOR_FN =
    InjectionToken<HttpInterceptorFn>('LEGACY_INTERCEPTOR_FN');

/// Includes the class-based interceptors registered with the
/// [HTTP_INTERCEPTORS] multi-provider in the current injector.
///
/// Prefer [withInterceptors] and functional interceptors.
HttpFeature withInterceptorsFromDi() {
  // The legacy interceptor function is provided through an intermediate
  // token so that, if these providers are included several times, every
  // multi-provider entry is the same function: `HttpInterceptorHandler`
  // dedups them and legacy interceptors do not run twice.
  return const HttpFeature._(HttpFeatureKind.legacyInterceptors, [
    FactoryProvider(_LEGACY_INTERCEPTOR_FN, legacyInterceptorFnFactory),
    ExistingProvider(HTTP_INTERCEPTOR_FNS, _LEGACY_INTERCEPTOR_FN, multi: true),
  ]);
}

/// Customizes the XSRF protection (cookie and header names). Incompatible
/// with [withNoXsrfProtection].
HttpFeature withXsrfConfiguration({String? cookieName, String? headerName}) {
  return HttpFeature._(HttpFeatureKind.customXsrfConfiguration, [
    if (cookieName != null) ValueProvider(XSRF_COOKIE_NAME, cookieName),
    if (headerName != null) ValueProvider(XSRF_HEADER_NAME, headerName),
  ]);
}

/// Disables XSRF protection. Incompatible with [withXsrfConfiguration].
HttpFeature withNoXsrfProtection() {
  return const HttpFeature._(HttpFeatureKind.noXsrfProtection, [ValueProvider(XSRF_ENABLED, false)]);
}

/// Adds JSONP support (`HttpClient.jsonp`). In the browser requests are
/// made with a `<script>` tag; on the server they fail with an
/// `HttpErrorResponse`.
///
/// Deprecated in Angular 22.1: JSONP can cause XSS vulnerabilities. Use
/// standard HTTP requests instead.
HttpFeature withJsonpSupport() {
  return HttpFeature._(HttpFeatureKind.jsonpSupport, [
    ...platform.jsonpBackendProviders(),
    const ValueProvider(HTTP_INTERCEPTOR_FNS, jsonpInterceptorFn, multi: true),
  ]);
}

/// Makes requests via the parent injector's `HttpClient` chain instead of
/// directly: once a request has passed this injector's interceptors it is
/// delegated to the parent's interceptors and backend. Cannot be combined
/// with [withFetch] or [withXhr].
HttpFeature withRequestsMadeViaParent() {
  return HttpFeature._(HttpFeatureKind.requestsMadeViaParent, [
    FactoryProvider(HttpBackend, () {
      final handlerFromParent = inject<HttpHandler?>(HttpHandler, skipSelf: true, optional: true);
      if (handlerFromParent == null) {
        throw StateError(
            'withRequestsMadeViaParent() can only be used when the parent injector also configures HttpClient');
      }
      return handlerFromParent;
    }),
  ]);
}

/// Uses the `fetch`-class backend of the platform: `FetchBackend` in the
/// browser, the `dart:io` backend on the server. Not required: it is the
/// default (deprecated in Angular for the same reason).
HttpFeature withFetch() {
  return HttpFeature._(HttpFeatureKind.fetch, platform.defaultBackendProviders());
}

/// Uses `XMLHttpRequest` (`HttpXhrBackend`) in the browser, which supports
/// upload progress events. On the server this selects the `dart:io`
/// backend, which also reports upload progress (Angular's server XHR,
/// `xhr2`, is deprecated).
HttpFeature withXhr() {
  return HttpFeature._(HttpFeatureKind.xhr, platform.xhrBackendProviders());
}
