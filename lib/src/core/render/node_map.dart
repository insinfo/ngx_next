/// Values associated with DOM nodes, which do not keep the nodes alive.
///
/// A native node may be wrapped by several Dart objects under dart2wasm,
/// where neither `identical` nor an [Expando] recognizes it: the browser has
/// its own implementation (see `createNodeMap`).
abstract interface class NodeMap<V extends Object> {
  V? operator [](Object node);

  /// Sets the value of [node], or removes it when [value] is null.
  void operator []=(Object node, V? value);
}

/// A [NodeMap] of nodes that are always the same Dart object: those of the
/// server DOM, and every JavaScript object under dart2js and DDC.
final class ExpandoNodeMap<V extends Object> implements NodeMap<V> {
  final Expando<V> _values = Expando();

  @override
  V? operator [](Object node) => _values[node];

  @override
  void operator []=(Object node, V? value) => _values[node] = value;
}
