// Ported from ngforms 5.0.0-dev.3
// `lib/src/directives/checkbox_value_accessor.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart' show Renderer;
import '../../../core/view/view.dart' show ElementRef;
import 'control_value_accessor.dart' show ChangeHandler, ControlValueAccessor, ngValueAccessor, TouchHandler;

const Provider checkboxValueAccessor = ExistingProvider(ngValueAccessor, CheckboxControlValueAccessor, multi: true);

/// The accessor for writing a value and listening to changes on a checkbox input element.
///
/// ### Example
///
/// ```html
/// <input type="checkbox" ngControl="rememberLogin">
/// ```
@Directive(
  selector: 'input[type=checkbox][ngControl],'
      'input[type=checkbox][ngFormControl],'
      'input[type=checkbox][ngModel]',
  providers: [checkboxValueAccessor],
  host: {
    '(change)': r'handleChange($event.target!.checked)',
    // TODO(compat): inherited from TouchHandler in ngforms; drop once the ngx
    // compiler merges the member metadata of mixins.
    '(blur)': 'touchHandler()',
  },
)
class CheckboxControlValueAccessor extends Object
    with TouchHandler, ChangeHandler<bool>
    implements ControlValueAccessor<bool> {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;

  CheckboxControlValueAccessor(this._elementRef, this._renderer);

  void handleChange(bool checked) {
    onChange(checked, rawValue: '$checked');
  }

  /// Writes the `checked` property.
  ///
  /// ngforms declares `writeValue(bool value)`, so a control without a value
  /// (null, e.g. `<input type="checkbox" ngControl="x">` without a model)
  /// throws a `TypeError` where parameter checks are on (VM, DDC, dart2js
  /// `-O1`), while AngularDart production builds (dart2js `-O4`, which omits
  /// them) write `checked = null`, which the DOM converts to false. The
  /// parameter accepts null and writes that converted value, so both build
  /// modes behave as AngularDart production builds.
  @override
  void writeValue(bool? value) {
    _renderer.setProperty(_elementRef.nativeElement, 'checked', value ?? false);
  }

  @override
  void onDisabledChanged(bool isDisabled) {
    _renderer.setProperty(_elementRef.nativeElement, 'disabled', isDisabled);
  }
}
