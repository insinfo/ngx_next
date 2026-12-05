// Port of angular/packages/forms/signals/src/schema/schema.ts.
import '../api/types.dart';
import '../errors.dart';
import 'path_node.dart';

FieldPathNode? _currentCompilingNode;
final Map<SchemaImpl, FieldPathNode> _compiledSchemas = {};
final Expando<SchemaImpl> _schemaImpls = Expando<SchemaImpl>('ngxSchema');

/// A schema function together with its compilation cache.
class SchemaImpl {
  SchemaImpl._(this._schemaFn);

  final void Function(SchemaPath<Object?> path) _schemaFn;

  /// Compiles the schema into a path tree. Compilation results are cached
  /// during a root compilation, which makes recursive schemas terminate.
  FieldPathNode compile() {
    final cached = _compiledSchemas[this];
    if (cached != null) return cached;
    final path = FieldPathNode.newRoot();
    _compiledSchemas[this] = path;
    final prev = _currentCompilingNode;
    try {
      _currentCompilingNode = path;
      _schemaFn(path.fieldPathProxy);
    } finally {
      _currentCompilingNode = prev;
    }
    return path;
  }

  /// The [SchemaImpl] of a schema function. Each function has exactly one
  /// (Angular wraps raw functions anew on every use; sharing the wrapper
  /// makes self-recursive raw schema functions terminate as well).
  static SchemaImpl create(Function schema) {
    final existing = _schemaImpls[schema];
    if (existing != null) return existing;
    final impl = SchemaImpl._(schema as void Function(SchemaPath<Object?>));
    _schemaImpls[schema] = impl;
    return impl;
  }

  /// Compiles [schema] as the root schema of a form.
  static FieldPathNode rootCompile(Function? schema) {
    try {
      _compiledSchemas.clear();
      if (schema == null) return FieldPathNode.newRoot();
      return create(schema).compile();
    } finally {
      _compiledSchemas.clear();
    }
  }
}

/// Throws unless [path] belongs to the schema currently being compiled.
void assertPathIsCurrent(SchemaPath<Object?> path) {
  if (!identical(_currentCompilingNode, FieldPathNode.unwrapFieldPath(path).root)) {
    throw SignalFormsError(
      SignalFormsErrorCode.pathOutsideSchema,
      'A FieldPath can only be used directly within the Schema that owns it, **not** outside of '
      'it or within a sub-schema.',
    );
  }
}
