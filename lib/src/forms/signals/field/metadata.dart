// Port of angular/packages/forms/signals/src/field/metadata.ts.
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../../../core/resource/resource.dart' show setInParamsFunction;
import '../api/rules/metadata.dart';
import '../api/types.dart';
import '../errors.dart';
import 'node.dart';

/// Metadata values of a field.
class FieldMetadataState {
  FieldMetadataState(this._node);

  final FieldNode _node;
  final Map<MetadataKey<Object?, Object?, Object?>, Object?> _metadata = {};

  /// Creates the values of managed keys (they may create resources and must
  /// exist eagerly).
  void runMetadataCreateLifecycle() {
    final logic = _node.logicNode.logic;
    if (!logic.hasMetadataKeys()) return;
    // Fields may be materialized while a resource's `params` runs, and the
    // managed keys below create resources: clear the flag meanwhile.
    final wasInParams = setInParamsFunction(false);
    try {
      untracked(() {
        for (final key in logic.getMetadataKeys().toList()) {
          if (key.isManaged) {
            runInInjectionContext(_node.structure.injector, () {
              final keyLogic = logic.getMetadata(key);
              final ctx = _node.context;
              _metadata[key] = key.runCreate(_node as FieldState<Object?>, () => keyLogic.compute(ctx));
            });
          }
        }
      });
    } finally {
      setInParamsFunction(wasInParams);
    }
  }

  R? get<R>(MetadataKey<R, Object?, Object?> key) {
    if (has(key)) {
      if (!_metadata.containsKey(key)) {
        if (key.isManaged) {
          throw SignalFormsError(
              SignalFormsErrorCode.managedMetadataLazyCreation, 'Managed metadata cannot be created lazily');
        }
        final logic = _node.logicNode.logic.getMetadata(key);
        final ctx = _node.context;
        _metadata[key] = key.createSignal(() => logic.compute(ctx));
      }
    }
    return _metadata[key] as R?;
  }

  bool has(MetadataKey<Object?, Object?, Object?> key) => _node.logicNode.logic.hasMetadata(key);
}
