// Platform implementation for the browser (dart2js and dart2wasm).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../../core/di/injector.dart';
import '../backend.dart';
import '../body.dart';
import '../browser/blob.dart';
import '../browser/fetch.dart';
import '../browser/jsonp_backend.dart';
import '../browser/xhr.dart';
import '../jsonp.dart';

/// DOM objects (`Blob`, `File`, `FormData`, `URLSearchParams`,
/// `ArrayBuffer`, typed arrays, `ReadableStream`, ...) are passed to the
/// platform as-is.
// ignore: invalid_runtime_check_with_js_interop_types
bool isNativeBody(Object body) => body is JSObject;

/// Port of `HttpRequest.detectContentTypeHeader` for DOM bodies.
/// The serialization of a native `URLSearchParams` body (transfer cache
/// keys), or null.
String? nativeUrlSearchParamsString(Object body) {
  // ignore: invalid_runtime_check_with_js_interop_types
  if (body is! JSObject || !body.instanceOfString('URLSearchParams')) return null;
  return body.callMethod<JSString>('toString'.toJS).toDart;
}

String? nativeBodyContentType(Object body) {
  final o = body as JSObject;
  if (o.instanceOfString('FormData')) return null;
  if (o.instanceOfString('Blob')) {
    final type = (o as web.Blob).type;
    return type.isEmpty ? null : type;
  }
  if (o.instanceOfString('ArrayBuffer')) return null;
  // Like Angular, other objects (URLSearchParams, typed arrays, streams) are
  // typed as JSON: `typeof body === 'object'`. (Dart `Uint8List` bodies,
  // the platform-neutral ArrayBuffer, never get here.)
  return 'application/json';
}

List<Object> defaultBackendProviders() => const [
      ClassProvider(FetchBackend, FetchBackend.new),
      ExistingProvider(HttpBackend, FetchBackend),
    ];

List<Object> xhrBackendProviders() => const [
      ClassProvider(HttpXhrBackend, HttpXhrBackend.new),
      ExistingProvider(HttpBackend, HttpXhrBackend),
    ];

List<Object> jsonpBackendProviders() => const [
      ClassProvider(JsonpCallbackContext, JsonpCallbackContext.window),
      ClassProvider(JsonpClientBackend, BrowserJsonpClientBackend.new),
    ];

String? locationHref() => web.window.location.href;

HttpBlob createPlatformBlob(Uint8List bytes, String type) =>
    JsHttpBlob(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type)));
