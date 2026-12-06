// Ported from ngforms 5.0.0-dev.3
// `lib/src/directives/number_value_accessor.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart' show Renderer;
import '../../../core/view/view.dart' show ElementRef;
import 'control_value_accessor.dart' show ChangeHandler, ControlValueAccessor, ngValueAccessor, TouchHandler;

const Provider numberValueAccessor = ExistingProvider(ngValueAccessor, NumberValueAccessor, multi: true);

/// The accessor for writing a number value and listening to changes that is
/// used by the `NgModel`, `NgFormControl`, and `NgControlName` directives.
///
///  ### Example
///
///  <input type="number" [(ngModel)]="age">
@Directive(
  selector: 'input[type=number][ngControl],'
      'input[type=number][ngFormControl],'
      'input[type=number][ngModel]',
  providers: [numberValueAccessor],
  host: {
    '(change)': r'handleChange($event.target!.value)',
    '(input)': r'handleChange($event.target!.value)',
    // TODO(compat): inherited from TouchHandler in ngforms; drop once the ngx
    // compiler merges the member metadata of mixins.
    '(blur)': 'touchHandler()',
  },
)
class NumberValueAccessor extends Object
    with TouchHandler, ChangeHandler<double?>
    implements ControlValueAccessor<Object?> {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;

  NumberValueAccessor(this._elementRef, this._renderer);

  void handleChange(String value) {
    onChange(value == '' ? null : double.parse(value), rawValue: value);
  }

  @override
  void writeValue(dynamic value) {
    _renderer.setProperty(_elementRef.nativeElement, 'value', '$value');
  }

  @override
  void onDisabledChanged(bool isDisabled) {
    _renderer.setProperty(_elementRef.nativeElement, 'disabled', isDisabled);
  }
}
