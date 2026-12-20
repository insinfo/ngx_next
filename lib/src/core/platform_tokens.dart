// Port of angular/packages/core/src/application/platform_tokens.ts.
// ignore_for_file: constant_identifier_names
import 'di/injector.dart';

Null _none() => null;

/// The HTTP request being rendered, as given to `renderApplication`
/// (`request`): a `dart:io` `HttpRequest`, or the request of any server
/// package. Null in the browser and when there is no request.
const InjectionToken<Object?> REQUEST =
    InjectionToken<Object?>('REQUEST', providedIn: 'platform', factory: _none);

/// The status and the headers of the response of a server render, which the
/// application can change:
///
/// ```dart
/// inject<ResponseInit?>(RESPONSE_INIT)?.status = 404;
/// ```
///
/// The server gives an instance to `renderApplication` (`responseInit`) and
/// applies it to its response. Null in the browser.
const InjectionToken<ResponseInit?> RESPONSE_INIT =
    InjectionToken<ResponseInit?>('RESPONSE_INIT', providedIn: 'platform', factory: _none);

/// Custom data about the request (`requestContext` of `renderApplication`).
/// Null in the browser.
const InjectionToken<Object?> REQUEST_CONTEXT =
    InjectionToken<Object?>('REQUEST_CONTEXT', providedIn: 'platform', factory: _none);

/// The options of an HTTP response. See [RESPONSE_INIT].
class ResponseInit {
  ResponseInit({this.status, this.statusText, Map<String, String>? headers}) : headers = headers ?? {};

  int? status;
  String? statusText;
  final Map<String, String> headers;
}
