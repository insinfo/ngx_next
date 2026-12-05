// Port of angular/packages/forms/signals/src/field/field_adapter.ts.
import '../../../core/signals/signals.dart';
import '../schema/path_node.dart';
import 'manager.dart';
import 'node.dart';
import 'state.dart';
import 'structure.dart';
import 'validation.dart';

/// Creates the parts of a field node (lets compat forms customize them).
abstract class FieldAdapter {
  FieldNodeStructure createStructure(FieldNode node, FieldNodeOptions options);
  ValidationState createValidationState(FieldNode node, FieldNodeOptions options);
  FieldNodeState createNodeState(FieldNode node, FieldNodeOptions options);
  FieldNode newChild(ChildFieldNodeOptions options);
  FieldNode newRoot(
      FormFieldManager fieldManager, WritableSignal<Object?> model, FieldPathNode pathNode, FieldAdapter adapter);
}

/// The default adapter.
class BasicFieldAdapter implements FieldAdapter {
  const BasicFieldAdapter();

  @override
  FieldNode newRoot(
      FormFieldManager fieldManager, WritableSignal<Object?> value, FieldPathNode pathNode, FieldAdapter adapter) {
    return FieldNode(RootFieldNodeOptions(
      fieldManager: fieldManager,
      value: value,
      pathNode: pathNode,
      logic: pathNode.builder.build(),
      fieldAdapter: adapter,
    ));
  }

  @override
  FieldNode newChild(ChildFieldNodeOptions options) => FieldNode(options);

  @override
  FieldNodeState createNodeState(FieldNode node, FieldNodeOptions options) => FieldNodeState(node);

  @override
  ValidationState createValidationState(FieldNode node, FieldNodeOptions options) => FieldValidationState(node);

  @override
  FieldNodeStructure createStructure(FieldNode node, FieldNodeOptions options) => node.createStructure(options);
}
