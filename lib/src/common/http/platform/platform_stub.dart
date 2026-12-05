// Platform implementation for platforms with neither dart:js_interop nor
// dart:io: there is no default backend, an `HttpBackend` must be provided.
import 'dart:typed_data';

import '../body.dart';

Never _unsupported(String what) =>
    throw UnsupportedError('$what is not available on this platform: provide an HttpBackend explicitly.');

/// Whether [body] is a platform-native body (DOM `Blob`, `FormData`, ...).
bool isNativeBody(Object body) => false;

/// The content type inferred for a native body.
/// The serialization of a native `URLSearchParams` body (transfer cache
/// keys), or null.
String? nativeUrlSearchParamsString(Object body) => null;

String? nativeBodyContentType(Object body) => null;

/// Providers of the default (`fetch`-class) backend.
List<Object> defaultBackendProviders() => _unsupported('The default HttpBackend');

/// Providers of the XHR backend.
List<Object> xhrBackendProviders() => _unsupported('HttpXhrBackend');

/// Providers of the JSONP backend.
List<Object> jsonpBackendProviders() => _unsupported('JsonpClientBackend');

/// The URL of the current page, if any.
String? locationHref() => null;

/// Creates a blob for the platform (a DOM Blob in the browser).
HttpBlob createPlatformBlob(Uint8List bytes, String type) => BytesHttpBlob(bytes, type: type);
