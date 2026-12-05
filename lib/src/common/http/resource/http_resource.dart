// Port of angular/packages/common/http/src/resource.ts and resource_api.ts.
import 'dart:async';
import 'dart:typed_data';

import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../body.dart';
import '../client.dart';
import '../context.dart';
import '../errors.dart';
import '../headers.dart';
import '../params.dart';
import '../request.dart';
import '../response.dart';
import '../transfer_cache.dart';
import '../util.dart';
import '../../../core/resource/resource.dart';

/// The options of an HTTP request made by `httpResource` (Angular's
/// `HttpResourceRequest`). See [HttpRequest] for the meaning of each field.
final class HttpResourceRequest {
  const HttpResourceRequest({
    required this.url,
    this.method = 'GET',
    this.body,
    this.params,
    this.headers,
    this.context,
    this.reportProgress = false,
    this.withCredentials = false,
    this.keepalive = false,
    this.cache,
    this.credentials,
    this.priority,
    this.mode,
    this.redirect,
    this.referrer,
    this.referrerPolicy,
    this.integrity,
    this.transferCache,
    this.timeout,
  });

  /// The URL, which may include query parameters (combined with [params]).
  final String url;

  /// The HTTP method (default `GET`).
  final String method;

  /// The request body, serialized like [HttpRequest.body].
  final Object? body;

  final HttpParams? params;
  final HttpHeaders? headers;
  final HttpContext? context;

  /// Whether `progress` is updated with download progress events.
  final bool reportProgress;

  final bool withCredentials;
  final bool keepalive;
  final HttpRequestCache? cache;
  final HttpRequestCredentials? credentials;
  final HttpRequestPriority? priority;
  final HttpRequestMode? mode;
  final HttpRequestRedirect? redirect;
  final String? referrer;
  final HttpReferrerPolicy? referrerPolicy;
  final String? integrity;

  /// Per-request transfer cache options
  /// ([HttpTransferCacheRequestOptions.disabled] opts out).
  final HttpTransferCacheRequestOptions? transferCache;

  /// The timeout in milliseconds.
  final int? timeout;
}

/// A [ResourceRef] that loads its value with an HTTP request (Angular's
/// `HttpResourceRef`).
abstract interface class HttpResourceRef<T> implements ResourceRef<T> {
  /// The headers of the last response (or error response), once the
  /// resource is `resolved` or in `error`.
  Signal<HttpHeaders?> get headers;

  /// The status code of the last response (or error response).
  Signal<int?> get statusCode;

  /// The latest download progress event, when `reportProgress` is set.
  Signal<HttpProgressEvent?> get progress;
}

/// Creates an [HttpResourceRef] whose value is parsed as [TRaw]: JSON
/// (`Object?`), text (`String`), bytes (`Uint8List`) or a blob ([HttpBlob]).
///
/// `T` is the type of the value. It is the raw body cast to `T` unless a
/// `parse` function converts it. When `T` is not nullable a `defaultValue`
/// is required (Angular's overload with `defaultValue`); with a nullable `T`
/// the value is `null` while unavailable.
final class HttpResourceVariant<TRaw> {
  const HttpResourceVariant._(this._responseType);

  final HttpResponseType<TRaw> _responseType;

  /// Creates a resource that makes a GET request to the URL computed by
  /// [url]; it reloads when the signals read by [url] change. A `null` URL
  /// makes the resource `idle`.
  ///
  /// Requests go through [HttpClient], so interceptors, testing and the
  /// transfer cache apply.
  HttpResourceRef<T> call<T extends Object?>(
    String? Function(ResourceParamsContext ctx) url, {
    T Function(TRaw raw)? parse,
    T? defaultValue,
    Injector? injector,
    ValueEqualityFn<T>? equal,
    String? debugName,
  }) {
    return _create<T>((ctx) {
      final u = url(ctx);
      return u == null ? null : _normalizeUrl(u, _responseType);
    }, parse, defaultValue, injector, equal, debugName);
  }

  /// Creates a resource that makes the request computed by [request]; it
  /// reloads when the signals read by [request] change. A `null` request
  /// makes the resource `idle`.
  HttpResourceRef<T> request<T extends Object?>(
    HttpResourceRequest? Function(ResourceParamsContext ctx) request, {
    T Function(TRaw raw)? parse,
    T? defaultValue,
    Injector? injector,
    ValueEqualityFn<T>? equal,
    String? debugName,
  }) {
    return _create<T>((ctx) {
      final r = request(ctx);
      return r == null ? null : _normalizeRequest(r, _responseType);
    }, parse, defaultValue, injector, equal, debugName);
  }

  HttpResourceRef<T> _create<T>(
    HttpRequest<Object?>? Function(ResourceParamsContext ctx) request,
    T Function(TRaw raw)? parse,
    T? defaultValue,
    Injector? injector,
    ValueEqualityFn<T>? equal,
    String? debugName,
  ) {
    final T initial = resolveResourceDefaultValue<T>(defaultValue, 'httpResource');
    if (ngDevModeEnabled && injector == null) assertResourceInInjectionContext('httpResource');
    final inj = injector ?? inject<Injector>(Injector);

    final cacheOptions = inj.get<TransferCacheConfig?>(CACHE_OPTIONS, optional: true);
    final transferState = cacheOptions?.getTransferState(inj);
    final originMap = inj.get<Map<String, String>?>(HTTP_TRANSFER_CACHE_ORIGIN_MAP, optional: true);

    Signal<ResourceStreamItem<T>>? getInitialStream(HttpRequest<Object?> req) {
      if (cacheOptions == null || transferState == null) return null;
      final cached = retrieveStateFromCache(req, cacheOptions, transferState, originMap);
      if (cached == null) return null;
      try {
        final body = cached.body;
        final T parsed = parse != null ? parse(body as TRaw) : body as T;
        return signal<ResourceStreamItem<T>>(ResourceStreamValue<T>(parsed));
      } catch (e) {
        if (ngDevModeEnabled) {
          consoleWarn('Angular detected an error while parsing the cached response for the httpResource at '
              '`${req.url}`. The resource will fall back to its default value and try again asynchronously. $e');
        }
      }
      return null;
    }

    return HttpResourceImpl<T, TRaw>._(
      inj,
      request,
      initial,
      debugName,
      parse,
      equal,
      cacheOptions != null && transferState != null ? getInitialStream : null,
    );
  }
}

/// The type of [httpResource]: JSON resources when called, and the
/// [text], [blob] and [arrayBuffer] variants.
final class HttpResourceFn extends HttpResourceVariant<Object?> {
  const HttpResourceFn._() : super._(HttpResponseType.json);

  /// Resources whose response body is parsed as a `String`.
  HttpResourceVariant<String> get text => const HttpResourceVariant<String>._(HttpResponseType.text);

  /// Resources whose response body is an [HttpBlob].
  HttpResourceVariant<HttpBlob> get blob => const HttpResourceVariant<HttpBlob>._(HttpResponseType.blob);

  /// Resources whose response body is the raw bytes.
  HttpResourceVariant<Uint8List> get arrayBuffer =>
      const HttpResourceVariant<Uint8List>._(HttpResponseType.arrayBuffer);
}

/// Creates a resource that fetches data with an HTTP request (Angular's
/// `httpResource`).
///
/// ```dart
/// final user = httpResource<User?>((_) => '/api/user/${id()}',
///     parse: (json) => User.fromJson(json! as Map<String, Object?>));
/// final readme = httpResource.text<String>((_) => '/README.md', defaultValue: '');
/// final search = httpResource.request<List<Object?>>(
///     (_) => HttpResourceRequest(url: '/api/search', method: 'POST', body: {'q': query()}),
///     parse: (json) => json! as List<Object?>, defaultValue: const []);
/// ```
///
/// The URL/request function receives a [ResourceParamsContext] whose
/// `chain` makes it depend on another resource.
const HttpResourceFn httpResource = HttpResourceFn._();

HttpRequest<Object?> _normalizeUrl(String url, HttpResponseType<Object?> responseType) =>
    HttpRequest<Object?>('GET', url, responseType: responseType);

HttpRequest<Object?> _normalizeRequest(HttpResourceRequest r, HttpResponseType<Object?> responseType) {
  return HttpRequest<Object?>(
    r.method,
    r.url,
    body: r.body,
    headers: r.headers,
    params: r.params,
    reportDownloadProgress: r.reportProgress,
    withCredentials: r.withCredentials,
    keepalive: r.keepalive,
    cache: r.cache,
    priority: r.priority,
    mode: r.mode,
    redirect: r.redirect,
    responseType: responseType,
    context: r.context,
    transferCache: r.transferCache,
    credentials: r.credentials,
    referrer: r.referrer,
    referrerPolicy: r.referrerPolicy,
    integrity: r.integrity,
    timeout: r.timeout,
  );
}

/// Implementation of [HttpResourceRef].
final class HttpResourceImpl<T, TRaw> extends ResourceImpl<T, HttpRequest<Object?>> implements HttpResourceRef<T> {
  HttpResourceImpl._(
    Injector injector,
    HttpRequest<Object?>? Function(ResourceParamsContext ctx) request,
    T defaultValue,
    String? debugName,
    this._parse,
    ValueEqualityFn<T>? equal,
    Signal<ResourceStreamItem<T>>? Function(HttpRequest<Object?> request)? getInitialStream,
  ) : super(request, null, defaultValue, equal, debugName, injector, getInitialStream: getInitialStream) {
    _client = injector.get<HttpClient>(HttpClient);
    // Reset whenever the request changes.
    _headers = linkedSignalFrom<Object, HttpHeaders?>(source: extRequest.call, computation: _reset);
    _progress = linkedSignalFrom<Object, HttpProgressEvent?>(source: extRequest.call, computation: _reset);
    _statusCode = linkedSignalFrom<Object, int?>(source: extRequest.call, computation: _reset);
    headers = computed<HttpHeaders?>(() {
      final s = status();
      return s == ResourceStatus.resolved || s == ResourceStatus.error ? _headers() : null;
    });
  }

  static Null _reset(Object source, PreviousValue<Object, Object?>? previous) => null;

  final T Function(TRaw raw)? _parse;
  late final HttpClient _client;
  late final WritableSignal<HttpHeaders?> _headers;
  late final WritableSignal<HttpProgressEvent?> _progress;
  late final WritableSignal<int?> _statusCode;

  @override
  late final Signal<HttpHeaders?> headers;

  @override
  Signal<HttpProgressEvent?> get progress => _progress.asReadonly();

  @override
  Signal<int?> get statusCode => _statusCode.asReadonly();

  @override
  Future<Signal<ResourceStreamItem<T>>> load(ResourceLoaderParams<HttpRequest<Object?>> params) {
    final abortSignal = params.abortSignal;
    final parse = _parse;
    StreamSubscription<HttpEvent<Object?>>? sub;
    var aborted = false;

    void onAbort() {
      aborted = true;
      sub?.cancel();
    }

    abortSignal.addListener(onAbort);

    WritableSignal<ResourceStreamItem<T>>? stream;
    final completer = Completer<Signal<ResourceStreamItem<T>>>();

    void send(ResourceStreamItem<T> item) {
      final s = stream;
      if (s == null) {
        final created = stream = signal<ResourceStreamItem<T>>(item);
        completer.complete(created);
      } else {
        s.set(item);
      }
    }

    sub = _client.send(params.params).listen(
      (event) {
        switch (event) {
          case HttpResponse<Object?>():
            _headers.set(event.headers);
            _statusCode.set(event.status);
            try {
              final body = event.body;
              send(ResourceStreamValue<T>(parse != null ? parse(body as TRaw) : body as T));
            } catch (error) {
              send(ResourceStreamError<T>(error));
            }
          case HttpDownloadProgressEvent():
            _progress.set(event);
          default:
            break;
        }
      },
      onError: (Object error) {
        if (error is HttpErrorResponse) {
          _headers.set(error.headers);
          _statusCode.set(error.status);
        }
        send(ResourceStreamError<T>(error));
        abortSignal.removeListener(onAbort);
      },
      onDone: () {
        if (!completer.isCompleted) {
          send(ResourceStreamError<T>(RuntimeError(HttpErrorCode.resourceCompletedBeforeProducingValue,
              ngDevModeEnabled ? 'Resource completed before producing a value' : null)));
        }
        abortSignal.removeListener(onAbort);
      },
      cancelOnError: true,
    );

    if (aborted) sub.cancel();

    return completer.future;
  }

  @override
  void set(T value) {
    super.set(value);
    _headers.set(null);
    _progress.set(null);
    _statusCode.set(null);
  }
}
