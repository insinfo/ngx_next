// Port of angular/packages/forms/signals/src/directive/bindings.ts.
import '../api/types.dart';
import '../util/type_guards.dart';

/// Field state properties forwarded to bound controls, in Angular's order.
const List<String> controlBindingNames = [
  'disabled', 'disabledReasons', 'dirty', 'errors', 'hidden', 'invalid', 'max', 'maxLength', 'min', //
  'minLength', 'name', 'pattern', 'pending', 'readonly', 'required', 'touched',
];

/// Reads the field state property bound under [key]
/// (`readFieldStateBindingValue`).
Object? readFieldStateBindingValue(ReadonlyFieldState<Object?> state, String key) => switch (key) {
      'disabled' => state.disabled(),
      'disabledReasons' => state.disabledReasons(),
      'dirty' => state.dirty(),
      'errors' => state.errors(),
      'hidden' => state.hidden(),
      'invalid' => state.invalid(),
      'max' => state.max?.call(),
      'maxLength' => state.maxLength?.call(),
      'min' => state.min?.call(),
      'minLength' => state.minLength?.call(),
      'name' => state.name(),
      'pattern' => state.pattern(),
      'pending' => state.pending(),
      'readonly' => state.readonly(),
      'required' => state.required(),
      'touched' => state.touched(),
      _ => null,
    };

/// Last values written to a control, keyed by binding name.
typedef ControlBindings = Map<String, Object?>;

/// Records [value] under [key]; returns whether it changed (`Object.is`).
bool bindingUpdated(ControlBindings bindings, String key, Object? value) {
  if (bindings.containsKey(key) && objectIs(bindings[key], value)) return false;
  bindings[key] = value;
  return true;
}
