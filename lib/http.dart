/// HTTP client: port of `@angular/common/http` (Angular 22).
///
/// ```dart
/// bootstrapApplication(App, providers: [
///   provideHttpClient([withInterceptors([authInterceptor])]),
/// ]);
///
/// class UserService {
///   final HttpClient http = inject<HttpClient>(HttpClient);
///
///   Stream<User> user(int id) => http
///       .get<Object?>('/api/users/$id')
///       .map((json) => User.fromJson(json! as Map<String, Object?>));
/// }
/// ```
///
/// ## Observables are cold Dart streams
///
/// Angular returns RxJS `Observable`s; this port returns `Stream`s with the
/// same semantics:
///
/// | Angular (RxJS)                          | ngx_next (Dart)                               |
/// | --------------------------------------- | --------------------------------------------- |
/// | cold `Observable`: request on subscribe | the request starts when the stream is listened |
/// | `subscribe()` twice: two requests       | `listen()` twice: two requests (`Stream.multi`) |
/// | `unsubscribe()` aborts the request      | `StreamSubscription.cancel()` aborts it       |
/// | `next(event)`                           | data event                                    |
/// | `error(HttpErrorResponse)`              | error event, then done                        |
/// | `complete()`                            | done event                                    |
/// | `retry(n)` / re-subscription            | listen again (or `retry` on a fresh listen)   |
/// | `firstValueFrom(obs)`                   | `stream.first` / `stream.single`              |
/// | `pipe(map(...))`                        | `stream.map(...)`                             |
///
/// Interceptors receive and return `Stream<HttpEvent<Object?>>`; an
/// interceptor that does not listen to `next(req)` does not send the
/// request. Events are delivered synchronously once a request is running
/// (e.g. `TestRequest.flush` delivers the response before returning), so
/// ordering matches Angular. One difference is inherent to Dart streams:
/// no event is delivered during the `listen()` call itself, so values an
/// Observable emits on subscription (`of(...)`, a transfer-cache hit, the
/// `Sent` event) arrive in the next microtask.
///
/// ## Typed requests
///
/// TypeScript overloads keyed on `observe` and `responseType` become
/// separate methods and a typed [HttpResponseType]:
///
/// | Angular                                           | ngx_next                                          |
/// | ------------------------------------------------- | ------------------------------------------------- |
/// | `get<T>(url)` (`observe: 'body'`)                 | `get<T>(url)`: `Stream<T>` (JSON cast to `T`)      |
/// | `get(url, {observe: 'response'})`                 | `getResponse<T>(url)`: `Stream<HttpResponse<T>>`   |
/// | `get(url, {observe: 'events'})`                   | `getEvents<T>(url)`: `Stream<HttpEvent<T>>`        |
/// | `get(url, {responseType: 'text'})`                | `get(url, responseType: HttpResponseType.text)`: `Stream<String>` |
/// | `responseType: 'arraybuffer'`                     | `HttpResponseType.arrayBuffer`: `Uint8List`        |
/// | `responseType: 'blob'`                            | `HttpResponseType.blob`: [HttpBlob]                |
/// | `request(method, url, options)`                   | `request` / `requestResponse` / `requestEvents`    |
/// | `request(httpRequest)`                            | `send(httpRequest)`: `Stream<HttpEvent<Object?>>`  |
///
/// The same applies to `head`, `options`, `delete`, `post`, `put`, `patch`,
/// `query` and `jsonp`. `headers` and `params` take [HttpHeaders] and
/// [HttpParams] (build them from maps: `HttpHeaders({'X-Id': '1'})`,
/// `HttpParams(fromObject: {'page': 2})`).
///
/// ## DOM types
///
/// `Blob` is [HttpBlob], `ArrayBuffer` is `Uint8List` and `FormData` is
/// [HttpFormData] in the platform-neutral API; in the browser native
/// `Blob`/`FormData`/`URLSearchParams`/`ArrayBuffer` bodies are accepted
/// too (see `package:ngx_next/http_browser.dart`).
///
/// ## Backends
///
/// `provideHttpClient()` picks the platform backend with a conditional
/// import: `fetch` in the browser (`withXhr()` selects XMLHttpRequest) and
/// `dart:io` on the server/VM. During server rendering, relative URLs
/// resolve against the rendered URL (the server platform includes
/// `serverHttpProviders` from `package:ngx_next/http_server.dart`).
///
/// ## Resources
///
/// [httpResource] creates signal-based resources. The generic [resource]
/// API it builds on is core's (`package:ngx_next/core.dart`), re-exported
/// here for convenience.
library;

export 'src/common/http/backend.dart';
export 'src/common/http/body.dart'
    show
        HttpResponseType,
        HttpBlob,
        BytesHttpBlob,
        HttpFormData,
        HttpFormDataEntry,
        HttpRequestCredentials,
        HttpRequestCache,
        HttpRequestMode,
        HttpRequestRedirect,
        HttpRequestPriority,
        HttpReferrerPolicy;
export 'src/common/http/body_parser.dart' show HTTP_FETCH_MAX_RESPONSE_SIZE;
export 'src/common/http/client.dart';
export 'src/common/http/context.dart';
export 'src/common/http/errors.dart' show HttpErrorCode, RuntimeError;
export 'src/common/http/headers.dart';
export 'src/common/http/interceptor.dart'
    show
        HttpInterceptor,
        HttpHandlerFn,
        HttpInterceptorFn,
        HttpHandlerFromFn,
        HTTP_INTERCEPTORS,
        HTTP_INTERCEPTOR_FNS,
        HTTP_ROOT_INTERCEPTOR_FNS,
        REQUESTS_CONTRIBUTE_TO_STABILITY;
export 'src/common/http/jsonp.dart' show JsonpClientBackend, JsonpInterceptor, jsonpInterceptorFn;
export 'src/common/http/params.dart';
export 'src/common/http/provider.dart';
export 'src/common/http/request.dart' show HttpRequest, HttpTransferCacheRequestOptions;
export 'src/common/http/resource/http_resource.dart'
    show HttpResourceRequest, HttpResourceRef, HttpResourceVariant, HttpResourceFn, httpResource;
export 'src/core/resource/resource.dart'
    show
        ResourceStatus,
        ResourceStreamItem,
        ResourceStreamValue,
        ResourceStreamError,
        ResourceSnapshot,
        ResourceValueSnapshot,
        ResourceErrorSnapshot,
        Resource,
        WritableResource,
        ResourceRef,
        ResourceValueError,
        ResourceDependencyError,
        ResourceParamsStatus,
        ResourceParamsContext,
        ResourceAbortedException,
        ResourceAbortSignal,
        ResourceAbortController,
        ResourceLoaderParams,
        ResourceLoader,
        ResourceStreamingLoader,
        resource;
export 'src/common/http/response.dart';
export 'src/common/http/transfer_cache.dart'
    show HttpTransferCacheOptions, HTTP_TRANSFER_CACHE_ORIGIN_MAP, withHttpTransferCache;
export 'src/common/http/xsrf.dart'
    show
        HttpXsrfTokenExtractor,
        HttpXsrfInterceptor,
        XSRF_ENABLED,
        XSRF_COOKIE_NAME,
        XSRF_HEADER_NAME,
        XSRF_DEFAULT_COOKIE_NAME,
        XSRF_DEFAULT_HEADER_NAME;
