// Port of angular/packages/forms/signals/src/api/rules/hidden.ts.
import '../../field/resolution.dart';
import '../../schema/path_node.dart';
import '../../schema/schema.dart';
import '../types.dart';

bool _always(Object? _) => true;

/// Hides the field at [path] (always, or while [when] returns true). Hidden
/// fields are not validated and do not count as touched/dirty.
void hidden<TValue>(SchemaPath<TValue> path, {LogicFn<TValue, bool>? when}) {
  assertPathIsCurrent(path);
  FieldPathNode.unwrapFieldPath(path).builder.addHiddenRule(when != null ? when as RawLogicFn : _always);
}
