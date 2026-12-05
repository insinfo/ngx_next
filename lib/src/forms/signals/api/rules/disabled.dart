// Port of angular/packages/forms/signals/src/api/rules/disabled.ts.
import '../../schema/path_node.dart';
import '../../schema/schema.dart';
import '../types.dart';

/// Disables the field at [path].
///
/// [when] decides whether the field is disabled: it returns a `bool`, or a
/// `String` (disabled, with that message). Without [when] the field is
/// always disabled. [message] is the reason given when [when] returns
/// `true` (Angular's `disabled(path, 'reason')`).
void disabled<TValue>(SchemaPath<TValue> path, {LogicFn<TValue, Object?>? when, String? message}) {
  assertPathIsCurrent(path);
  final pathNode = FieldPathNode.unwrapFieldPath(path);
  pathNode.builder.addDisabledReasonRule((ctx) {
    final fieldTree = ctx.node.fieldTree;
    Object? result = message ?? true;
    if (when != null) {
      result = when(ctx as FieldContext<TValue>);
      if (result == true && message != null) result = message;
    }
    if (result is String) return DisabledReason(fieldTree, result);
    return result == true ? DisabledReason(fieldTree) : null;
  });
}
