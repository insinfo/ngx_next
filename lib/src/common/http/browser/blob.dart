// Browser bodies: DOM `Blob` interop for [HttpBlob] and conversion of
// serialized request bodies to the values accepted by fetch/XHR.
import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../body.dart';

/// An [HttpBlob] wrapping a DOM `Blob` (what the browser backends return
/// for [HttpResponseType.blob]). No data is copied into Dart until
/// [bytes]/[text] are called.
final class JsHttpBlob implements HttpBlob {
  JsHttpBlob(this.blob);

  /// The native blob (e.g. for `URL.createObjectURL`).
  final web.Blob blob;

  @override
  String get type => blob.type;

  @override
  int get size => blob.size;

  @override
  Future<Uint8List> bytes() async => (await blob.arrayBuffer().toDart).toDart.asUint8List();

  @override
  Future<String> text() async => (await blob.text().toDart).toDart;

  @override
  String toString() => 'HttpBlob(size: $size, type: $type)';
}

/// DOM conversions for [HttpBlob].
extension HttpBlobToJS on HttpBlob {
  /// The blob as a DOM `Blob`: the wrapped one for [JsHttpBlob], a new one
  /// for in-memory blobs. Other implementations are read asynchronously.
  Future<web.Blob> toJSBlob() async {
    final self = this;
    if (self is JsHttpBlob) return self.blob;
    if (self is BytesHttpBlob) return _bytesToBlob(self.data, self.type);
    return _bytesToBlob(await self.bytes(), self.type);
  }
}

web.Blob _bytesToBlob(Uint8List bytes, String type) =>
    web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: type));

/// Whether [body] (a serialized request body) can only be converted
/// asynchronously (custom [HttpBlob] implementations).
bool needsAsyncConversion(Object? body) {
  if (body is HttpBlob) return body is! JsHttpBlob && body is! BytesHttpBlob;
  if (body is HttpFormData) {
    return body.entries.any((e) => needsAsyncConversion(e.value));
  }
  return false;
}

/// Converts a serialized request body ([HttpRequest.serializeBody]) to a
/// fetch/XHR body. Must only be called when [needsAsyncConversion] is false.
JSAny? toJsBodySync(Object? body) {
  if (body == null) return null;
  if (body is String) return body.toJS;
  if (body is HttpBlob) {
    if (body is JsHttpBlob) return body.blob;
    final b = body as BytesHttpBlob;
    return _bytesToBlob(b.data, b.type);
  }
  if (body is HttpFormData) {
    final form = web.FormData();
    for (final e in body.entries) {
      final value = e.value;
      if (value is String) {
        form.append(e.name, value.toJS);
      } else {
        form.append(e.name, toJsBodySync(value)! as web.Blob, e.filename!);
      }
    }
    return form;
  }
  final bytes = asBytes(body);
  if (bytes != null) return bytes.toJS;
  // A native DOM body.
  return body as JSAny;
}

/// Converts a serialized request body to a fetch/XHR body, reading custom
/// [HttpBlob]s first.
Future<JSAny?> toJsBody(Object? body) async {
  if (!needsAsyncConversion(body)) return toJsBodySync(body);
  if (body is HttpBlob) return body.toJSBlob();
  final form = web.FormData();
  for (final e in (body! as HttpFormData).entries) {
    final value = e.value;
    if (value is String) {
      form.append(e.name, value.toJS);
    } else {
      form.append(e.name, await (value as HttpBlob).toJSBlob(), e.filename!);
    }
  }
  return form;
}
