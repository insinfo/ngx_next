// Port of angular/packages/common/http/src/response.ts.
import 'headers.dart';

/// Type enumeration for the different kinds of [HttpEvent]. The indexes
/// match Angular's numeric enum.
enum HttpEventType {
  /// The request was sent out over the wire.
  sent,

  /// An upload progress event was received.
  uploadProgress,

  /// The response status code and headers were received.
  responseHeader,

  /// A download progress event was received.
  downloadProgress,

  /// The full response including the body was received.
  response,

  /// A custom event from an interceptor or a backend.
  user,
}

/// Union type for all possible events on the response stream, typed
/// according to the expected type of the response body [T].
///
/// The subtypes are [HttpSentEvent], [HttpUploadProgressEvent],
/// [HttpDownloadProgressEvent], [HttpHeaderResponse], [HttpResponse] and
/// [HttpUserEvent] (which may be extended for custom events), so events can
/// be matched exhaustively with a `switch`.
sealed class HttpEvent<T> {
  HttpEventType get type;
}

/// An event indicating that the request was sent to the server.
final class HttpSentEvent implements HttpEvent<Never> {
  const HttpSentEvent();

  @override
  HttpEventType get type => HttpEventType.sent;

  @override
  bool operator ==(Object other) => other is HttpSentEvent;

  @override
  int get hashCode => HttpEventType.sent.hashCode;

  @override
  String toString() => 'HttpSentEvent()';
}

/// Base class for progress events.
sealed class HttpProgressEvent implements HttpEvent<Never> {
  const HttpProgressEvent({required this.loaded, this.total});

  /// Number of bytes uploaded or downloaded.
  final int loaded;

  /// Total number of bytes to upload or download, when computable.
  final int? total;
}

/// A download progress event.
final class HttpDownloadProgressEvent extends HttpProgressEvent {
  const HttpDownloadProgressEvent({required super.loaded, super.total, this.partialText});

  @override
  HttpEventType get type => HttpEventType.downloadProgress;

  /// The partial response body downloaded so far. Only present if the
  /// response type is text.
  final String? partialText;

  @override
  bool operator ==(Object other) =>
      other is HttpDownloadProgressEvent &&
      other.loaded == loaded &&
      other.total == total &&
      other.partialText == partialText;

  @override
  int get hashCode => Object.hash(HttpEventType.downloadProgress, loaded, total, partialText);

  @override
  String toString() => 'HttpDownloadProgressEvent(loaded: $loaded, total: $total)';
}

/// An upload progress event. The fetch backend does not report upload
/// progress.
final class HttpUploadProgressEvent extends HttpProgressEvent {
  const HttpUploadProgressEvent({required super.loaded, super.total});

  @override
  HttpEventType get type => HttpEventType.uploadProgress;

  @override
  bool operator ==(Object other) => other is HttpUploadProgressEvent && other.loaded == loaded && other.total == total;

  @override
  int get hashCode => Object.hash(HttpEventType.uploadProgress, loaded, total);

  @override
  String toString() => 'HttpUploadProgressEvent(loaded: $loaded, total: $total)';
}

/// A user-defined event. Extend it to send custom events through the
/// interceptor chain; they are forwarded by every interceptor and backend.
class HttpUserEvent<T> implements HttpEvent<Never> {
  const HttpUserEvent();

  @override
  HttpEventType get type => HttpEventType.user;
}

/// An error that represents a failed attempt to `JSON.parse` text coming
/// back from the server, bundled with the text that failed to parse.
final class HttpJsonParseError {
  const HttpJsonParseError(this.error, this.text);
  final Object error;
  final String text;

  @override
  String toString() => 'HttpJsonParseError($error)';
}

/// Base class for [HttpResponse], [HttpHeaderResponse] and
/// [HttpErrorResponse].
abstract class HttpResponseBase {
  HttpResponseBase({
    HttpHeaders? headers,
    int? status,
    String? statusText,
    String? url,
    this.redirected,
    this.responseType,
    int defaultStatus = 200,
    String defaultStatusText = 'OK',
  })  : headers = headers ?? HttpHeaders(),
        status = status ?? defaultStatus,
        statusText = (statusText == null || statusText.isEmpty) ? defaultStatusText : statusText,
        url = (url == null || url.isEmpty) ? null : url;

  /// All response headers.
  final HttpHeaders headers;

  /// Response status code.
  final int status;

  /// Textual description of the status code, defaults to `OK`. Deprecated:
  /// with HTTP/2 and later this stays `OK` for every status.
  final String statusText;

  /// URL of the resource retrieved, or null if not available.
  final String? url;

  /// Whether the status code falls in the 2xx range.
  bool get ok => status >= 200 && status < 300;

  /// Whether the response was redirected (fetch and server backends only).
  final bool? redirected;

  /// The fetch `Response.type` (`basic`, `cors`, `opaque`,
  /// `opaqueredirect`, `error`); only set by the fetch and server backends.
  final String? responseType;

  /// [HttpEventType.response] or [HttpEventType.responseHeader].
  HttpEventType get type;
}

/// A partial HTTP response which only includes the status and header data,
/// but no response body. Emitted on the event stream only when progress
/// events are requested.
final class HttpHeaderResponse extends HttpResponseBase implements HttpEvent<Never> {
  HttpHeaderResponse({super.headers, super.status, super.statusText, super.url});

  @override
  HttpEventType get type => HttpEventType.responseHeader;

  /// Copies this response, overriding the given fields.
  HttpHeaderResponse clone({HttpHeaders? headers, int? status, String? statusText, String? url}) {
    return HttpHeaderResponse(
      headers: headers ?? this.headers,
      status: status ?? this.status,
      statusText: (statusText == null || statusText.isEmpty) ? this.statusText : statusText,
      url: (url == null || url.isEmpty) ? this.url : url,
    );
  }

  @override
  String toString() => 'HttpHeaderResponse($status $statusText, $url)';
}

const Object _unchanged = _Unchanged();

class _Unchanged {
  const _Unchanged();
}

/// A full HTTP response, including a typed response body (which may be null
/// if one was not returned).
final class HttpResponse<T> extends HttpResponseBase implements HttpEvent<T> {
  HttpResponse({
    this.body,
    super.headers,
    super.status,
    super.statusText,
    super.url,
    super.redirected,
    super.responseType,
  });

  /// The response body, or null if one was not returned.
  final T? body;

  @override
  HttpEventType get type => HttpEventType.response;

  /// Copies this response, overriding the given fields. Pass `body: null`
  /// to clear the body; omit it to keep the current one.
  HttpResponse<V> clone<V>({
    Object? body = _unchanged,
    HttpHeaders? headers,
    int? status,
    String? statusText,
    String? url,
    bool? redirected,
    String? responseType,
  }) {
    return HttpResponse<V>(
      body: (identical(body, _unchanged) ? this.body : body) as V?,
      headers: headers ?? this.headers,
      status: status ?? this.status,
      statusText: (statusText == null || statusText.isEmpty) ? this.statusText : statusText,
      url: (url == null || url.isEmpty) ? this.url : url,
      redirected: redirected ?? this.redirected,
      responseType: responseType ?? this.responseType,
    );
  }

  /// Re-types the response body without copying the other fields' values.
  HttpResponse<V> retype<V>() => this is HttpResponse<V> ? this as HttpResponse<V> : clone<V>();

  @override
  String toString() => 'HttpResponse($status $statusText, $url)';
}

/// A response that represents an error or failure, either from a
/// non-successful HTTP status, an error while executing the request, or some
/// other failure which occurred during the parsing of the response.
///
/// Every error emitted on an `HttpClient` stream is wrapped in an
/// [HttpErrorResponse]. [error] contains either the underlying error object
/// or the error body returned by the server.
final class HttpErrorResponse extends HttpResponseBase implements Exception {
  HttpErrorResponse({
    this.error,
    HttpHeaders? headers,
    int? status,
    String? statusText,
    String? url,
    bool? redirected,
    String? responseType,
  })  : message = _message(status, statusText, url),
        super(
          headers: headers,
          status: status,
          statusText: statusText,
          url: url,
          redirected: redirected,
          responseType: responseType,
          defaultStatus: 0,
          defaultStatusText: 'Unknown Error',
        );

  // A 2xx status means the body could not be parsed; otherwise the request
  // failed in transit or the server returned an unsuccessful status. Like
  // Angular, the message uses the raw init values (`undefined` when absent).
  static String _message(int? status, String? statusText, String? url) {
    final u = (url == null || url.isEmpty) ? '(unknown url)' : url;
    final s = status ?? 0;
    if (s >= 200 && s < 300) return 'Http failure during parsing for $u';
    return 'Http failure response for $u: ${status ?? 'undefined'} ${statusText ?? 'undefined'}';
  }

  /// Always `'HttpErrorResponse'`.
  String get name => 'HttpErrorResponse';

  /// A description of the failure.
  final String message;

  /// The error body returned by the server or the underlying error.
  final Object? error;

  /// Errors are never okay, even when the status code is in the 2xx range.
  @override
  bool get ok => false;

  @override
  HttpEventType get type => HttpEventType.response;

  @override
  String toString() => 'HttpErrorResponse: $message';
}

/// HTTP status codes, as per
/// https://www.iana.org/assignments/http-status-codes/http-status-codes.xhtml
abstract final class HttpStatusCode {
  static const int continue_ = 100;
  static const int switchingProtocols = 101;
  static const int processing = 102;
  static const int earlyHints = 103;

  static const int ok = 200;
  static const int created = 201;
  static const int accepted = 202;
  static const int nonAuthoritativeInformation = 203;
  static const int noContent = 204;
  static const int resetContent = 205;
  static const int partialContent = 206;
  static const int multiStatus = 207;
  static const int alreadyReported = 208;
  static const int imUsed = 226;

  static const int multipleChoices = 300;
  static const int movedPermanently = 301;
  static const int found = 302;
  static const int seeOther = 303;
  static const int notModified = 304;
  static const int useProxy = 305;
  static const int unused = 306;
  static const int temporaryRedirect = 307;
  static const int permanentRedirect = 308;

  static const int badRequest = 400;
  static const int unauthorized = 401;
  static const int paymentRequired = 402;
  static const int forbidden = 403;
  static const int notFound = 404;
  static const int methodNotAllowed = 405;
  static const int notAcceptable = 406;
  static const int proxyAuthenticationRequired = 407;
  static const int requestTimeout = 408;
  static const int conflict = 409;
  static const int gone = 410;
  static const int lengthRequired = 411;
  static const int preconditionFailed = 412;
  static const int payloadTooLarge = 413;
  static const int uriTooLong = 414;
  static const int unsupportedMediaType = 415;
  static const int rangeNotSatisfiable = 416;
  static const int expectationFailed = 417;
  static const int imATeapot = 418;
  static const int misdirectedRequest = 421;
  static const int unprocessableEntity = 422;
  static const int locked = 423;
  static const int failedDependency = 424;
  static const int tooEarly = 425;
  static const int upgradeRequired = 426;
  static const int preconditionRequired = 428;
  static const int tooManyRequests = 429;
  static const int requestHeaderFieldsTooLarge = 431;
  static const int unavailableForLegalReasons = 451;

  static const int internalServerError = 500;
  static const int notImplemented = 501;
  static const int badGateway = 502;
  static const int serviceUnavailable = 503;
  static const int gatewayTimeout = 504;
  static const int httpVersionNotSupported = 505;
  static const int variantAlsoNegotiates = 506;
  static const int insufficientStorage = 507;
  static const int loopDetected = 508;
  static const int notExtended = 510;
  static const int networkAuthenticationRequired = 511;
}
