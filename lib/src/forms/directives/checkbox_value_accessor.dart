// Port of angular/packages/forms/src/directives/checkbox_value_accessor.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import 'control_value_accessor.dart';

const Provider checkboxValueAccessor = ExistingProvider(NG_VALUE_ACCESSOR, CheckboxControlValueAccessor, multi: true);

/// A [ControlValueAccessor] for writing a value and listening to changes on
/// a checkbox input element.
///
/// ```html
/// <input type="checkbox" [formControl]="rememberLoginControl">
/// ```
@Directive(
  selector:
      'input[type=checkbox]:not([ngNoCva])[formControlName],input[type=checkbox]:not([ngNoCva])[formControl],input[type=checkbox]:not([ngNoCva])[ngModel]',
  host: {'(change)': 'onChange(\$event.target?.checked)', '(blur)': 'onTouched()'},
  providers: [checkboxValueAccessor],
)
class CheckboxControlValueAccessor extends BuiltInControlValueAccessor {
  CheckboxControlValueAccessor() : super();

  /// Sets the "checked" property on the input element.
  @override
  void writeValue(Object? value) {
    setProperty('checked', value);
  }
}
