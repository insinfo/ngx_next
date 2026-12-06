// Ported from ngforms 5.0.0-dev.3
// `lib/src/directives/default_value_accessor.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart' show Renderer;
import '../../../core/view/view.dart' show ElementRef;
import 'control_value_accessor.dart';
import 'shared.dart' show setElementDisabled;

const Provider defaultValueAccessor = ExistingProvider(ngValueAccessor, DefaultValueAccessor, multi: true);

/// The default accessor for writing a value and listening to changes that is
/// used by the `NgModel`, `NgFormControl`, and `NgControlName` directives.
///
/// ### Example
///     <input type="text" ngControl="searchQuery">
///
/// DOM access goes through the platform-neutral [Renderer] (ngforms injects
/// the `dart:html` element), so the accessor also works on the server.
@Directive(
  selector: 'input:not([type=checkbox])[ngControl],'
      'textarea[ngControl],'
      'input:not([type=checkbox])[ngFormControl],'
      'textarea[ngFormControl],'
      'input:not([type=checkbox])[ngModel],'
      'textarea[ngModel],[ngDefaultControl]',
  providers: [defaultValueAccessor],
  host: {
    '(input)': r'handleChange($event.target!.value)',
    // TODO(compat): inherited from TouchHandler in ngforms; drop once the ngx
    // compiler merges the member metadata of mixins.
    '(blur)': 'touchHandler()',
  },
)
class DefaultValueAccessor extends Object
    with TouchHandler, ChangeHandler<String>
    implements ControlValueAccessor<dynamic> {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;

  DefaultValueAccessor(this._elementRef, this._renderer);

  void handleChange(String value) {
    onChange(value, rawValue: value);
  }

  @override
  void writeValue(dynamic value) {
    var normalizedValue = value ?? '';
    _renderer.setProperty(_elementRef.nativeElement, 'value', normalizedValue);
  }

  @override
  void onDisabledChanged(bool isDisabled) {
    setElementDisabled(_renderer, _elementRef.nativeElement, isDisabled);
  }
}
