// Port of angular/packages/forms/signals/src/schema/path_node.ts.
//
// Angular exposes a path node through a JS `Proxy` (`p.name.first`). In Dart
// a `SchemaPath<T>` is a zero-cost extension type over [FieldPathNode]
// (`p['name']['first']`, see api/types.dart).
import '../api/types.dart';
import 'logic.dart';
import 'logic_node.dart';
import 'schema.dart';

/// A node in the tree of paths of a schema.
class FieldPathNode {
  FieldPathNode._(this.keys, FieldPathNode? root, this._parent, this._keyInParent) {
    this.root = root ?? this;
    if (_parent == null) _logicBuilder = LogicNodeBuilder.newRoot();
  }

  /// Keys from the root of the schema to this node (`String` or [dynamicKey]).
  final List<Object> keys;
  late final FieldPathNode root;
  final FieldPathNode? _parent;
  final Object? _keyInParent;
  final Map<Object, FieldPathNode> _children = {};
  LogicNodeBuilder? _logicBuilder;

  /// The typed path handle given to schema functions.
  SchemaPath<Object?> get fieldPathProxy => this as SchemaPath<Object?>;

  /// The logic builder of this path (shared with the corresponding child
  /// builder of the parent's logic builder).
  LogicNodeBuilder get builder => _logicBuilder ?? _parent!.builder.getChild(_keyInParent!);

  /// Gets (or creates) the child path node for [key].
  FieldPathNode getChild(Object key) {
    final existing = _children[key];
    if (existing != null) return existing;
    final child = FieldPathNode._([...keys, key], root, this, key);
    _children[key] = child;
    return child;
  }

  /// Merges the compiled logic of [other] into this path, optionally guarded
  /// by [predicate].
  void mergeIn(SchemaImpl other, [Predicate? predicate]) {
    final path = other.compile();
    builder.mergeIn(path.builder, predicate);
  }

  /// Returns the path node behind a [SchemaPath].
  static FieldPathNode unwrapFieldPath(SchemaPath<Object?> path) => path as FieldPathNode;

  static FieldPathNode newRoot() => FieldPathNode._(const [], null, null, null);
}
