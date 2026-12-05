// Port of angular/packages/forms/signals/src/field/state.ts.
import 'dart:async';

import '../../../core/signals/signals.dart';
import '../api/types.dart';
import '../util/abort.dart';
import '../util/array.dart';
import 'debounce.dart';
import 'node.dart';
import 'util.dart';

/// Interaction state of a field: touched, dirty, disabled, hidden, ...
class FieldNodeState {
  FieldNodeState(this._node) {
    _dirty = computed<bool>(() {
      final selfDirtyValue = _selfDirty() && !_isNonInteractive();
      return _node.structure
          .reduceChildren<bool>(selfDirtyValue, (child, value) => value || child.nodeState.dirty(), shortCircuitTrue);
    });
    _touched = computed<bool>(() {
      final selfTouchedValue = _selfTouched() && !_isNonInteractive();
      return _node.structure.reduceChildren<bool>(
          selfTouchedValue, (child, value) => value || child.nodeState.touched(), shortCircuitTrue);
    });
    disabledReasons = computed<List<DisabledReason>>(
      () => [
        ...?_node.structure.parent?.nodeState.disabledReasons.call(),
        ..._node.logicNode.logic.disabledReasons.compute(_node.context),
      ],
      equal: shallowArrayEquals,
    );
    _disabled = computed<bool>(() => disabledReasons().isNotEmpty);
    readonly = computed<bool>(() =>
        (_node.structure.parent?.nodeState.readonly.call() ?? false) ||
        _node.logicNode.logic.readonly.compute(_node.context));
    hidden = computed<bool>(() =>
        (_node.structure.parent?.nodeState.hidden.call() ?? false) ||
        _node.logicNode.logic.hidden.compute(_node.context));
    name = computed<String>(() {
      final parent = _node.structure.parent;
      if (parent == null) return _node.structure.fieldManager.rootName;
      return '${parent.name()}.${_node.structure.keyInParent()}';
    });
    debouncer = computed<FutureOr<void> Function(FormAbortSignal signal)?>(() {
      final logic = _node.logicNode.logic;
      if (logic.hasMetadata(DEBOUNCER)) {
        final debouncerLogic = logic.getMetadata(DEBOUNCER);
        final debouncer = debouncerLogic.compute(_node.context);
        if (debouncer != null) {
          return (FormAbortSignal signal) => debouncer(_node.context as FieldContext<Object?>, signal);
        }
      }
      return _node.structure.parent?.nodeState.debouncer.call();
    });
    _isNonInteractive = computed<bool>(() => hidden() || disabled() || readonly());
  }

  final FieldNode _node;
  final WritableSignal<bool> _selfTouched = signal(false);
  final WritableSignal<bool> _selfDirty = signal(false);

  void markAsTouched() => _selfTouched.set(true);
  void markAsDirty() => _selfDirty.set(true);
  void markAsPristine() => _selfDirty.set(false);
  void markAsUntouched() => _selfTouched.set(false);

  /// The `[formField]` directives bound to this field.
  final WritableSignal<List<FormFieldBinding>> formFieldBindings = signal<List<FormFieldBinding>>(const []);

  // dirty/touched/disabled are getters so that the compat layer can derive
  // them from a classic AbstractControl (Angular's CompatNodeState overrides).
  late final Signal<bool> _dirty;
  late final Signal<bool> _touched;
  late final Signal<bool> _disabled;
  Signal<bool> get dirty => _dirty;
  Signal<bool> get touched => _touched;
  Signal<bool> get disabled => _disabled;
  late final Signal<List<DisabledReason>> disabledReasons;
  late final Signal<bool> readonly;
  late final Signal<bool> hidden;
  late final Signal<String> name;
  late final Signal<FutureOr<void> Function(FormAbortSignal signal)?> debouncer;
  late final Signal<bool> _isNonInteractive;
}
