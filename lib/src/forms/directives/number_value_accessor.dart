// Port of angular/packages/forms/src/directives/number_value_accessor.ts.
import '../../common/util/js.dart' show jsParseFloat;
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import 'control_value_accessor.dart';

const Provider numberValueAccessor = ExistingProvider(NG_VALUE_ACCESSOR, NumberValueAccessor, multi: true);

/// `value == '' ? null : parseFloat(value)` for the string value of a
/// number/range input.
double? parseNumericInputValue(Object? value) {
  if (value == '') return null;
  if (value is num) return value.toDouble();
  return jsParseFloat(value == null ? 'null' : value.toString());
}

/// The [ControlValueAccessor] for writing a number value and listening to
/// number input changes. The value accessor is used by the
/// `FormControlDirective`, `FormControlName`, and `NgModel` directives.
///
/// ```html
/// <input type="number" [formControl]="totalCountControl">
/// ```
@Directive(
  selector:
      'input[type=number]:not([ngNoCva])[formControlName],input[type=number]:not([ngNoCva])[formControl],input[type=number]:not([ngNoCva])[ngModel]',
  host: {'(input)': 'onChange(\$event.target?.value)', '(blur)': 'onTouched()'},
  providers: [numberValueAccessor],
)
class NumberValueAccessor extends BuiltInControlValueAccessor {
  NumberValueAccessor() : super();

  /// Sets the "value" property on the input element.
  @override
  void writeValue(Object? value) {
    // The value needs to be normalized for IE9, otherwise it is set to
    // 'null' when null
    final normalizedValue = value ?? '';
    setProperty('value', normalizedValue);
  }

  /// Registers a function called when the control value changes.
  @override
  void registerOnChange(void Function(Object? value) fn) {
    onChange = (value) {
      fn(parseNumericInputValue(value));
    };
  }
}
