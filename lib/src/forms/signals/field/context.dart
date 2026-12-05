// Port of angular/packages/forms/signals/src/field/context.ts.
import '../../../core/signals/signals.dart';
import '../../model/model.dart' show AbstractControl;
import '../api/types.dart';
import '../errors.dart';
import '../schema/path_node.dart';
import 'node.dart';
import 'resolution.dart';

/// Implementation behind [FieldContext].
class FieldNodeContext {
  FieldNodeContext(this.node);

  final FieldNode node;
  final Map<FieldPathNode, Signal<FieldNode>> _cache = {};

  /// Resolves [target] relative to this field.
  FieldNode resolveNode(SchemaPath<Object?> target) {
    final targetPathNode = FieldPathNode.unwrapFieldPath(target);
    var resolver = _cache[targetPathNode];
    if (resolver == null) {
      resolver = computed<FieldNode>(() {
        FieldNode? field = node;
        var stepsRemaining = getBoundPathDepth();
        while (stepsRemaining > 0 || !field!.structure.logic.hasLogic(targetPathNode.root.builder)) {
          stepsRemaining--;
          field = field!.structure.parent;
          if (field == null) {
            throw SignalFormsError(SignalFormsErrorCode.pathNotInFieldTree, 'Path is not part of this field tree.');
          }
        }
        for (final key in targetPathNode.keys) {
          field = field!.structure.getChild(key);
          if (field == null) {
            throw SignalFormsError(
              SignalFormsErrorCode.pathResolutionFailed,
              'Cannot resolve path .${targetPathNode.keys.join('.')} relative to field '
              '${['<root>', ...node.structure.pathKeys()].join('.')}.',
            );
          }
        }
        return field!;
      });
      _cache[targetPathNode] = resolver;
    }
    return resolver();
  }

  Object resolve(SchemaPath<Object?> target) => resolveNode(target);

  FieldNode stateOfNode(SchemaPath<Object?> target) => resolveNode(target);

  WritableSignal<Object?> get value => node.structure.value;
  Signal<String> get key => node.structure.keyInParent;
  Signal<List<String>> get pathKeys => node.structure.pathKeys;

  late final Signal<int> index = computed<int>(() {
    final key = this.key();
    if (untracked(node.structure.parent!.value.call) is! List) {
      throw SignalFormsError(SignalFormsErrorCode.parentNotArray, 'Cannot access index, parent field is not an array.');
    }
    return int.parse(key);
  });

  Object? valueOf(SchemaPath<Object?> target) {
    final result = resolveNode(target).value();
    if (result is AbstractControl) {
      throw SignalFormsError(
        SignalFormsErrorCode.abstractControlInForm,
        "Tried to read an 'AbstractControl' value from a 'form()'. Did you mean to use 'compatForm()' instead?",
      );
    }
    return result;
  }
}
