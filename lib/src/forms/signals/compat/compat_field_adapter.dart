// Port of angular/packages/forms/signals/compat/src/compat_field_adapter.ts.
import '../../../core/signals/signals.dart';
import '../../model/model.dart' show AbstractControl;
import '../field/field_adapter.dart';
import '../field/manager.dart';
import '../field/node.dart';
import '../field/state.dart';
import '../field/structure.dart';
import '../field/validation.dart';
import '../schema/path_node.dart';
import '../util/deep_signal.dart' show readProperty;
import 'compat_field_node.dart';
import 'compat_node_state.dart';
import 'compat_structure.dart';
import 'compat_validation_state.dart';

/// A field adapter creating compat nodes (which proxy the state and value of
/// a classic [AbstractControl]) for the classic controls found in the model,
/// and regular nodes elsewhere.
class CompatFieldAdapter implements FieldAdapter {
  const CompatFieldAdapter();

  static const BasicFieldAdapter basicAdapter = BasicFieldAdapter();

  /// Creates a regular or compat root node, depending on whether the model
  /// holds a control.
  @override
  FieldNode newRoot(
      FormFieldManager fieldManager, WritableSignal<Object?> value, FieldPathNode pathNode, FieldAdapter adapter) {
    if (value() is AbstractControl) {
      return createCompatNode(RootFieldNodeOptions(
        fieldManager: fieldManager,
        value: value,
        pathNode: pathNode,
        logic: pathNode.builder.build(),
        fieldAdapter: adapter,
      ));
    }
    return basicAdapter.newRoot(fieldManager, value, pathNode, adapter);
  }

  /// Creates a regular or compat node state, depending on whether the node
  /// has a control.
  @override
  FieldNodeState createNodeState(FieldNode node, FieldNodeOptions options) {
    if (options is! CompatFieldNodeOptions) return basicAdapter.createNodeState(node, options);
    return CompatNodeState(node as CompatFieldNode, options as CompatFieldNodeOptions);
  }

  /// Creates a regular or compat structure, depending on whether the node has
  /// a control.
  @override
  FieldNodeStructure createStructure(FieldNode node, FieldNodeOptions options) {
    if (options is! CompatFieldNodeOptions) return basicAdapter.createStructure(node, options);
    return CompatStructure(node, options as CompatFieldNodeOptions);
  }

  /// Creates a regular or compat validation state, depending on whether the
  /// node has a control.
  @override
  ValidationState createValidationState(FieldNode node, FieldNodeOptions options) {
    if (options is! CompatFieldNodeOptions) return basicAdapter.createValidationState(node, options);
    return CompatValidationState(node as CompatFieldNode, options as CompatFieldNodeOptions);
  }

  /// Creates a regular or compat child node, depending on whether its value
  /// is a control.
  @override
  FieldNode newChild(ChildFieldNodeOptions options) {
    final value = readProperty(options.parent.value(), options.initialKeyInParent);
    if (value is AbstractControl) return createCompatNode(options);
    return FieldNode(options);
  }
}

/// Creates a [CompatFieldNode] from [options].
CompatFieldNode createCompatNode(FieldNodeOptions options) {
  final Signal<AbstractControl<Object?>> control = switch (options) {
    RootFieldNodeOptions(:final value) => computed<AbstractControl<Object?>>(() => value() as AbstractControl<Object?>),
    ChildFieldNodeOptions(:final parent, :final initialKeyInParent) => computed<AbstractControl<Object?>>(
        () => readProperty(parent.value(), initialKeyInParent) as AbstractControl<Object?>),
  };
  return CompatFieldNode(withControl(options, control));
}
