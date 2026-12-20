// Port of angular/packages/private/testing/src/webmcp_mock.ts.
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

@JS('JSON.stringify')
external JSString? _stringify(JSAny? value);

@JS('Object.defineProperty')
external void _defineProperty(JSObject target, String name, JSObject descriptor);

@JS('Promise.resolve')
external JSPromise<JSAny?> _resolve(JSAny? value);

// `Future.toJS` cannot reject with a JS error.
@JS('Promise.reject')
external JSPromise<JSAny?> _reject(JSAny? reason);

JSObject _object(Map<String, JSAny?> properties) {
  final object = JSObject();
  properties.forEach((name, value) => object[name] = value);
  return object;
}

/// A partial `ModelContext` of the WebMCP API.
class ModelContextMock {
  final Map<String, JSObject> _tools = {};

  /// The arguments of the calls to `registerTool`.
  final List<JSObject> registrations = [];

  late final JSObject _context =
      _object({'registerTool': _registerTool.toJS});

  JSPromise<JSAny?> _registerTool(JSObject tool, JSObject options) {
    registrations.add(tool);
    final name = (tool['name'] as JSString).toDart;
    if (_tools.containsKey(name)) {
      return _reject(web.DOMException('A tool named $name is already registered', 'InvalidStateError'));
    }
    _tools[name] = tool;
    (options['signal'] as web.AbortSignal?)
        ?.addEventListener('abort', ((web.Event _) => _tools.remove(name)).toJS);
    return _resolve(null);
  }

  /// The names of the registered tools.
  List<String> get toolNames => [..._tools.keys];

  /// The registered tool [name], without its function, as JSON.
  Map<String, Object?> tool(String name) =>
      jsonDecode(_stringify(_tools[name])!.toDart) as Map<String, Object?>;

  /// Executes the tool [name] and returns its result as JSON.
  Future<Object?> executeTool(String name, [Map<String, Object?> input = const {}, web.AbortSignal? signal]) async {
    final client = _object({'signal': signal ?? web.AbortController().signal});
    final result = await _tools[name]!.callMethod<JSPromise<JSAny?>>('execute'.toJS, input.jsify(), client).toDart;
    final json = _stringify(result)?.toDart;
    return json == null ? null : jsonDecode(json);
  }
}

/// Installs a WebMCP mock as `document.modelContext`.
ModelContextMock installWebMcpMock() {
  final mock = ModelContextMock();
  _defineProperty(web.document, 'modelContext', _object({'value': mock._context, 'configurable': true.toJS}));
  return mock;
}

/// Removes the mock from the document.
void uninstallWebMcpMock() => web.document.delete('modelContext'.toJS);
