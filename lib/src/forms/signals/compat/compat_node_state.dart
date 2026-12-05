// Port of angular/packages/forms/signals/compat/src/compat_node_state.ts.
import '../../../core/signals/signals.dart';
import '../../model/model.dart' show AbstractControl;
import '../field/state.dart';
import 'compat_field_node.dart';
import 'compat_structure.dart';

/// A [FieldNodeState] wrapping a classic control and proxying its state.
class CompatNodeState extends FieldNodeState {
  CompatNodeState(this.compatNode, CompatFieldNodeOptions options)
      : _control = options.control,
        super(compatNode) {
    _compatTouched = getControlEventsSignal<bool>(options, (c) => c.touched);
    _compatDirty = getControlEventsSignal<bool>(options, (c) => c.dirty);
    final controlDisabled = getControlStatusSignal<bool>(options, (c) => c.disabled);
    _compatDisabled = computed<bool>(() => controlDisabled() || disabledReasons().isNotEmpty);
  }

  final CompatFieldNode compatNode;
  final Signal<AbstractControl<Object?>> _control;
  late final Signal<bool> _compatTouched;
  late final Signal<bool> _compatDirty;
  late final Signal<bool> _compatDisabled;

  @override
  Signal<bool> get touched => _compatTouched;

  @override
  Signal<bool> get dirty => _compatDirty;

  @override
  Signal<bool> get disabled => _compatDisabled;

  @override
  void markAsDirty() => _control().markAsDirty();

  @override
  void markAsTouched() => _control().markAsTouched();

  @override
  void markAsPristine() => _control().markAsPristine();

  @override
  void markAsUntouched() => _control().markAsUntouched();
}
