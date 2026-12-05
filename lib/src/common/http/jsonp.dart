// Port of the platform-neutral parts of angular/packages/common/http/src/jsonp.ts.
// The `<script>`-based backend lives in `browser/jsonp_backend.dart`.
import '../../core/di/injector.dart';
import 'backend.dart';
import 'body.dart';
import 'errors.dart';
import 'interceptor.dart';
import 'request.dart';
import 'response.dart';
import 'util.dart';

/// Error text given when a JSONP script is injected but doesn't invoke the
/// callback passed in its URL.
// ignore: constant_identifier_names
const String JSONP_ERR_NO_CALLBACK = 'JSONP injected script did not invoke callback.';

/// Error text given when a request is passed to the [JsonpClientBackend]
/// that doesn't have the JSONP method.
// ignore: constant_identifier_names
const String JSONP_ERR_WRONG_METHOD = 'JSONP requests must use JSONP request method.';

// ignore: constant_identifier_names
const String JSONP_ERR_WRONG_RESPONSE_TYPE = 'JSONP requests must use Json response type.';

/// Error text given when a request passed to the [JsonpClientBackend] has
/// headers set.
// ignore: constant_identifier_names
const String JSONP_ERR_HEADERS_NOT_SUPPORTED = 'JSONP requests do not support headers.';

/// Error text given when a JSONP request URL is not absolute HTTP(S).
// ignore: constant_identifier_names
const String JSONP_ERR_UNSAFE_URL = 'JSONP requests only support absolute URLs with HTTP(S) protocols.';

final RegExp _allowedJsonpUrl = RegExp(r'^https?://', caseSensitive: false);

/// Processes [HttpRequest]s with the JSONP method by performing JSONP style
/// requests (a `<script>` tag calling back into the page).
///
/// Deprecated in Angular 22.1: JSONP can cause XSS vulnerabilities. Use
/// standard HTTP requests instead.
///
/// The browser implementation is provided by `withJsonpSupport()`. On the
/// server, JSONP requests fail with an [HttpErrorResponse]: there is no page
/// to run the script in (Angular would wait for a callback that never
/// comes and keep the render unstable).
abstract class JsonpClientBackend implements HttpBackend {
  /// Validates the method, response type, headers and URL of a JSONP
  /// request, throwing a [RuntimeError] like Angular's backend.
  static void validateRequest(HttpRequest<Object?> req) {
    if (req.method != 'JSONP') {
      throw RuntimeError(HttpErrorCode.jsonpWrongMethod, ngDevModeEnabled ? JSONP_ERR_WRONG_METHOD : null);
    } else if (!identical(req.responseType, HttpResponseType.json)) {
      throw RuntimeError(HttpErrorCode.jsonpWrongResponseType, ngDevModeEnabled ? JSONP_ERR_WRONG_RESPONSE_TYPE : null);
    }
    if (req.headers.keys().isNotEmpty) {
      throw RuntimeError(
          HttpErrorCode.jsonpHeadersNotSupported, ngDevModeEnabled ? JSONP_ERR_HEADERS_NOT_SUPPORTED : null);
    }
    if (!_allowedJsonpUrl.hasMatch(req.urlWithParams)) {
      throw RuntimeError(HttpErrorCode.jsonpUnsafeUrl, ngDevModeEnabled ? JSONP_ERR_UNSAFE_URL : null);
    }
  }
}

/// The JSONP backend on platforms without a DOM (the server): validates the
/// request like the browser backend, then fails it.
class UnsupportedJsonpClientBackend extends JsonpClientBackend {
  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> req) {
    JsonpClientBackend.validateRequest(req);
    return Stream<HttpEvent<Object?>>.error(HttpErrorResponse(
      url: req.urlWithParams,
      status: 0,
      statusText: 'JSONP Error',
      error: UnsupportedError('JSONP requests cannot be made on this platform (no DOM to load the script).'),
    ));
  }
}

/// Identifies requests with the JSONP method and shifts them to the
/// [JsonpClientBackend].
Stream<HttpEvent<Object?>> jsonpInterceptorFn(HttpRequest<Object?> req, HttpHandlerFn next) {
  if (req.method == 'JSONP') {
    return inject<JsonpClientBackend>(JsonpClientBackend).handle(req);
  }
  // Fall through for normal HTTP requests.
  return next(req);
}

/// Class-based interceptor shifting JSONP requests to the
/// [JsonpClientBackend].
class JsonpInterceptor implements HttpInterceptor {
  JsonpInterceptor() : _injector = inject<EnvironmentInjector>(EnvironmentInjector);

  final EnvironmentInjector _injector;

  @override
  Stream<HttpEvent<Object?>> intercept(HttpRequest<Object?> initialRequest, HttpHandler next) {
    return _injector.runInContext(() => jsonpInterceptorFn(initialRequest, next.handle));
  }
}
