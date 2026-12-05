// Platform implementation for the Dart VM (server-side rendering, tools).
import 'dart:typed_data';

import '../../../core/di/injector.dart';
import '../backend.dart';
import '../body.dart';
import '../jsonp.dart';
import '../server/io_backend.dart';

bool isNativeBody(Object body) => false;

/// The serialization of a native `URLSearchParams` body (transfer cache
/// keys), or null.
String? nativeUrlSearchParamsString(Object body) => null;

String? nativeBodyContentType(Object body) => null;

List<Object> defaultBackendProviders() => const [
      ClassProvider(IoHttpBackend, IoHttpBackend.new),
      ExistingProvider(HttpBackend, IoHttpBackend),
    ];

/// The server has no XHR: the dart:io backend also reports upload progress.
List<Object> xhrBackendProviders() => defaultBackendProviders();

List<Object> jsonpBackendProviders() => const [
      ClassProvider(JsonpClientBackend, UnsupportedJsonpClientBackend.new),
    ];

/// The server's page URL comes from the render (see `serverHttpProviders`).
String? locationHref() => null;

HttpBlob createPlatformBlob(Uint8List bytes, String type) => BytesHttpBlob(bytes, type: type);
