// Port of angular/packages/forms/signals/src/api/rules/readonly.ts.
import '../../field/resolution.dart';
import '../../schema/path_node.dart';
import '../../schema/schema.dart';
import '../types.dart';

bool _always(Object? _) => true;

/// Makes the field at [path] read-only (always, or while [when] returns
/// true).
void readonly<TValue>(SchemaPath<TValue> path, {LogicFn<TValue, bool>? when}) {
  assertPathIsCurrent(path);
  FieldPathNode.unwrapFieldPath(path).builder.addReadonlyRule(when != null ? when as RawLogicFn : _always);
}
