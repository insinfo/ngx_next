// Port of angular/packages/common/http/src/interceptor.ts.
import '../../core/di/injector.dart';
import 'backend.dart';
import 'request.dart';
import 'response.dart';
import 'xsrf.dart';

/// Intercepts and handles an [HttpRequest] or [HttpResponse] (class-based
/// interceptors, registered with the [HTTP_INTERCEPTORS] multi-provider and
/// enabled by `withInterceptorsFromDi()`).
///
/// Most interceptors transform the outgoing request before passing it to
/// the next interceptor in the chain, by calling `next.handle(req)`. An
/// interceptor may transform the response event stream as well, by applying
/// stream operators on the stream returned by `next.handle()`, handle the
/// request entirely, or emit several responses.
///
/// Prefer functional interceptors ([HttpInterceptorFn] + `withInterceptors`).
abstract interface class HttpInterceptor {
  Stream<HttpEvent<Object?>> intercept(HttpRequest<Object?> req, HttpHandler next);
}

/// Represents the next interceptor in an interceptor chain, or the real
/// backend if there are no further interceptors.
///
/// It may be called any number of times within the scope of the request
/// being intercepted, for any number of downstream requests, or not at all.
typedef HttpHandlerFn = Stream<HttpEvent<Object?>> Function(HttpRequest<Object?> req);

/// A functional interceptor: middleware that `HttpClient` calls when a
/// request is made. Interceptors run in the injection context of the
/// environment injector that configured them, so they may call `inject()`.
///
/// ```dart
/// Stream<HttpEvent<Object?>> authInterceptor(HttpRequest<Object?> req, HttpHandlerFn next) {
///   final token = inject<AuthService>(AuthService).token;
///   return next(req.clone(headers: req.headers.set('Authorization', 'Bearer $token')));
/// }
/// ```
typedef HttpInterceptorFn = Stream<HttpEvent<Object?>> Function(HttpRequest<Object?> req, HttpHandlerFn next);

/// Invokes an interceptor chain: each interceptor is turned into a
/// [ChainedInterceptorFn] which closes over the rest of the chain; the last
/// one delegates to the final handler passed when the chain is invoked.
typedef ChainedInterceptorFn = Stream<HttpEvent<Object?>> Function(
    HttpRequest<Object?> req, HttpHandlerFn finalHandlerFn);

Stream<HttpEvent<Object?>> interceptorChainEndFn(HttpRequest<Object?> req, HttpHandlerFn finalHandlerFn) =>
    finalHandlerFn(req);

/// An [HttpHandler] backed by a function.
final class HttpHandlerFromFn implements HttpHandler {
  const HttpHandlerFromFn(this._fn);
  final HttpHandlerFn _fn;

  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> req) => _fn(req);
}

/// Adapts a class-based [HttpInterceptor] to the [ChainedInterceptorFn]
/// interface.
ChainedInterceptorFn adaptLegacyInterceptorToChain(ChainedInterceptorFn chainTailFn, HttpInterceptor interceptor) {
  return (initialRequest, finalHandlerFn) => interceptor.intercept(
        initialRequest,
        HttpHandlerFromFn((downstreamRequest) => chainTailFn(downstreamRequest, finalHandlerFn)),
      );
}

/// Wraps a functional interceptor so that it runs in [injector]'s injection
/// context.
ChainedInterceptorFn chainedInterceptorFn(
    ChainedInterceptorFn chainTailFn, HttpInterceptorFn interceptorFn, EnvironmentInjector injector) {
  return (initialRequest, finalHandlerFn) => injector.runInContext(
        () => interceptorFn(initialRequest, (downstreamRequest) => chainTailFn(downstreamRequest, finalHandlerFn)),
      );
}

/// Multi-provider token of the class-based [HttpInterceptor]s (each value is
/// an [HttpInterceptor]).
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> HTTP_INTERCEPTORS = InjectionToken<List<Object?>>('HTTP_INTERCEPTORS');

/// Multi-provider token of the functional interceptors ([HttpInterceptorFn]).
/// Defaults to the XSRF interceptor.
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> HTTP_INTERCEPTOR_FNS =
    InjectionToken<List<Object?>>('HTTP_INTERCEPTOR_FNS', factory: _defaultInterceptorFns);

List<Object?> _defaultInterceptorFns() => const <Object?>[xsrfInterceptorFn];

/// Multi-provider token of functional interceptors that are only applied by
/// the root `HttpClient` (transfer cache, server relative URLs).
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> HTTP_ROOT_INTERCEPTOR_FNS =
    InjectionToken<List<Object?>>('HTTP_ROOT_INTERCEPTOR_FNS');

/// Whether in-flight requests keep the application unstable (registered as
/// `PendingTasks`), so SSR waits for them. Defaults to true.
// ignore: constant_identifier_names
const InjectionToken<bool> REQUESTS_CONTRIBUTE_TO_STABILITY =
    InjectionToken<bool>('REQUESTS_CONTRIBUTE_TO_STABILITY', factory: _true);

bool _true() => true;

/// Creates an [HttpInterceptorFn] which lazily builds a chain from the
/// class-based interceptors ([HTTP_INTERCEPTORS]) and runs requests through
/// it.
HttpInterceptorFn legacyInterceptorFnFactory() {
  ChainedInterceptorFn? chain;
  return (req, handler) {
    if (chain == null) {
      final interceptors = inject<List<Object?>?>(HTTP_INTERCEPTORS, optional: true) ?? const <Object?>[];
      // Wrapped right-to-left so the execution order is left-to-right.
      ChainedInterceptorFn c = interceptorChainEndFn;
      for (var i = interceptors.length - 1; i >= 0; i--) {
        c = adaptLegacyInterceptorToChain(c, interceptors[i]! as HttpInterceptor);
      }
      chain = c;
    }
    return chain!(req, handler);
  };
}
