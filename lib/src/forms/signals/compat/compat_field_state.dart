// Port of the `CompatFieldState` type of
// angular/packages/forms/signals/src/api/types.ts.
//
// Angular types the state of a field whose model value is a classic control
// as `CompatFieldState<TControl>` (a field state of the control value, with a
// `control` signal). Dart cannot compute such types: the `control` signal is
// available on every field state through this extension, and throws for
// fields that do not wrap a control.
import '../../../core/signals/signals.dart';
import '../../model/model.dart' show AbstractControl;
import '../api/types.dart';
import '../field/node.dart';
import 'compat_field_node.dart';

/// Access to the classic control wrapped by a compat field (a field of a
/// [compatForm] whose model value is an [AbstractControl]).
extension CompatFieldState on ReadonlyFieldState<Object?> {
  /// The classic control wrapped by this field.
  ///
  /// Throws a [StateError] if the field does not wrap a control.
  Signal<AbstractControl<Object?>> get control {
    final node = (fieldTree as Object) as FieldNode;
    if (node is CompatFieldNode) return node.control;
    throw StateError("The field '<root>${node.debugPath}' does not wrap an AbstractControl: 'control' is only "
        'available on compatForm() fields whose model value is a control.');
  }
}
