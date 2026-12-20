// The WebMCP API of the browser (`document.modelContext`).
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../resource/resource.dart' show ResourceAbortController, ResourceAbortSignal;
import 'types.dart';

extension type _ModelContext(JSObject _) implements JSObject {
  external JSPromise<JSAny?> registerTool(JSObject tool, JSObject options);
}

/// The `ModelContext` of the page, or null when WebMCP is not supported.
Object? findModelContext() {
  // It moved from `navigator` to `document` in the specification.
  return _modelContextOf(web.document) ?? _modelContextOf(web.window.navigator);
}

JSObject? _modelContextOf(JSObject host) {
  final context = host['modelContext'];
  // The check of `registerTool` guards against DOM clobbering (such as
  // `<form id="modelContext">`), which gives an element.
  if (context == null || !context.isA<JSObject>()) return null;
  final object = context as JSObject;
  return object['registerTool'].isA<JSFunction>() ? object : null;
}

/// Registers [tool] until [unregister] is aborted; [execute] runs it.
Future<void> registerTool(
    Object modelContext, WebMcpToolDescriptor tool, ResourceAbortSignal unregister, WebMcpToolExecute execute) async {
  final registration = web.AbortController();
  unregister.addListener(() => registration.abort());

  final jsTool = JSObject()
    ..['name'] = tool.name.toJS
    ..['description'] = tool.description.toJS
    ..['execute'] = ((JSAny? args, [JSObject? client]) => _execute(args, client, unregister, execute)).toJS;
  if (tool.title case final title?) jsTool['title'] = title.toJS;
  if (tool.inputSchema case final schema?) jsTool['inputSchema'] = schema.jsify();
  if (tool.outputSchema case final schema?) jsTool['outputSchema'] = schema.jsify();
  if (tool.annotations case final annotations?) jsTool['annotations'] = annotations.toJson().jsify();

  final options = JSObject()..['signal'] = registration.signal;
  try {
    await (modelContext as _ModelContext).registerTool(jsTool, options).toDart;
  } catch (_) {
    // The injector may be destroyed before the registration completes: the
    // browser then rejects it with an `AbortError`, which is expected.
    if (unregister.aborted) return;
    rethrow;
  }
}

JSPromise<JSAny?> _execute(
    JSAny? args, JSObject? client, ResourceAbortSignal unregister, WebMcpToolExecute execute) {
  Future<JSAny?> run() async {
    final result = await execute(_decodeArguments(args), WebMcpClient(_signalOf(client, unregister)));
    return result.jsify();
  }

  return JSPromise<JSAny?>(((JSFunction resolve, JSFunction reject) {
    run().then(
      (result) => resolve.callAsFunction(null, result),
      // `Future.toJS` would hide the message from the agent.
      onError: (Object error) => reject.callAsFunction(null, _toJsError(error)),
    );
  }).toJS);
}

@JS('JSON.stringify')
external JSString? _stringify(JSAny? value);

/// The arguments are JSON: decoding them gives the Dart types of `dart:convert`
/// (integers stay integers under dart2wasm).
Map<String, Object?> _decodeArguments(JSAny? args) {
  final json = args == null ? null : _stringify(args)?.toDart;
  final decoded = json == null ? null : jsonDecode(json);
  return decoded is Map<String, Object?> ? decoded : <String, Object?>{};
}

/// A signal aborted when the client aborts the execution or the tool is
/// unregistered.
ResourceAbortSignal _signalOf(JSObject? client, ResourceAbortSignal unregister) {
  final clientSignal = client?['signal'] as web.AbortSignal?;
  if (clientSignal == null) return unregister;
  final controller = ResourceAbortController();
  if (clientSignal.aborted || unregister.aborted) {
    controller.abort();
  } else {
    unregister.addListener(controller.abort);
    clientSignal.addEventListener('abort', ((web.Event _) => controller.abort()).toJS);
  }
  return controller.signal;
}

JSAny _toJsError(Object error) {
  if (error is JSObject) return error;
  return globalContext.getProperty<JSFunction>('Error'.toJS).callAsConstructor<JSObject>('$error'.toJS);
}
