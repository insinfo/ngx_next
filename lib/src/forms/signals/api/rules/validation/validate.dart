// Port of angular/packages/forms/signals/src/api/rules/validation/validate.ts
// and validate_tree.ts.
import '../../../field/validation.dart';
import '../../../schema/path_node.dart';
import '../../../schema/schema.dart';
import '../../types.dart';

/// Adds a synchronous validator to [path]. [logic] returns null, a
/// `ValidationError` or a list of them; errors without a field are
/// attached to the validated field.
void validate<TValue>(SchemaPath<TValue> path, FieldValidator<TValue> logic) {
  assertPathIsCurrent(path);
  FieldPathNode.unwrapFieldPath(path)
      .builder
      .addSyncErrorRule((ctx) => addDefaultField(logic(ctx as FieldContext<TValue>), ctx.node.fieldTree));
}

/// Adds a synchronous validator that may report errors on any field of the
/// subtree (set `ValidationError.fieldTree`).
void validateTree<TValue>(SchemaPath<TValue> path, TreeValidator<TValue> logic) {
  assertPathIsCurrent(path);
  FieldPathNode.unwrapFieldPath(path)
      .builder
      .addSyncTreeErrorRule((ctx) => addDefaultField(logic(ctx as FieldContext<TValue>), ctx.node.fieldTree));
}
