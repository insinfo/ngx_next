// Port of angular/packages/forms/src/directives/range_value_accessor.ts.
import '../../common/util/js.dart' show jsParseFloat, jsToString;
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import 'control_value_accessor.dart';
import 'number_value_accessor.dart' show parseNumericInputValue;

const Provider rangeValueAccessor = ExistingProvider(NG_VALUE_ACCESSOR, RangeValueAccessor, multi: true);

/// The [ControlValueAccessor] for writing a range value and listening to
/// range input changes. The value accessor is used by the
/// `FormControlDirective`, `FormControlName`, and `NgModel` directives.
///
/// ```html
/// <input type="range" [formControl]="ageControl">
/// ```
@Directive(
  selector:
      'input[type=range]:not([ngNoCva])[formControlName],input[type=range]:not([ngNoCva])[formControl],input[type=range]:not([ngNoCva])[ngModel]',
  host: {
    '(change)': 'onChange(\$event.target?.value)',
    '(input)': 'onChange(\$event.target?.value)',
    '(blur)': 'onTouched()',
  },
  providers: [rangeValueAccessor],
)
class RangeValueAccessor extends BuiltInControlValueAccessor {
  RangeValueAccessor() : super();

  /// Sets the "value" property on the input element.
  @override
  void writeValue(Object? value) {
    setProperty('value', value is num ? value.toDouble() : jsParseFloat(jsToString(value)));
  }

  /// Registers a function called when the control value changes.
  @override
  void registerOnChange(void Function(Object? value) fn) {
    onChange = (value) {
      fn(parseNumericInputValue(value));
    };
  }
}
