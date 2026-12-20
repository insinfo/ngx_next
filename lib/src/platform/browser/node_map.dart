// [NodeMap] over the nodes of the browser.
import 'dart:js_interop';

import '../../core/render/node_map.dart';

/// Whether a JavaScript object may have several Dart wrappers.
const bool _isWasm = bool.fromEnvironment('dart.tool.dart2wasm');

NodeMap<V> createNodeMap<V extends Object>() => _isWasm ? _WeakNodeMap<V>() : ExpandoNodeMap<V>();

/// Whether [a] and [b] are the same JavaScript object.
bool isSameNode(Object? a, Object? b) => identical(a, b) || (_isWasm && a == b);

/// The wrappers of a node are equal, but have no useful hash code: the values
/// are kept by a JavaScript `WeakMap`.
final class _WeakNodeMap<V extends Object> implements NodeMap<V> {
  final _JSWeakMap _values = _JSWeakMap();

  @override
  V? operator [](Object node) => (_values.get(node as JSObject) as JSBoxedDartObject?)?.toDart as V?;

  @override
  void operator []=(Object node, V? value) {
    if (value == null) {
      _values.delete(node as JSObject);
    } else {
      _values.set(node as JSObject, value.toJSBox);
    }
  }
}

@JS('WeakMap')
extension type _JSWeakMap._(JSObject _) implements JSObject {
  external factory _JSWeakMap();

  external JSAny? get(JSObject key);
  external void set(JSObject key, JSAny? value);
  external void delete(JSObject key);
}
