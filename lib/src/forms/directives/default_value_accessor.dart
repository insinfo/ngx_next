// Port of angular/packages/forms/src/directives/default_value_accessor.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/render/dom_adapter.dart';
import 'control_value_accessor.dart';

/// Provider which adds [DefaultValueAccessor] to the [NG_VALUE_ACCESSOR]
/// multi-provider list.
// ignore: constant_identifier_names
const Provider DEFAULT_VALUE_ACCESSOR = ExistingProvider(NG_VALUE_ACCESSOR, DefaultValueAccessor, multi: true);

final RegExp _androidRegExp = RegExp(r'android (\d+)');

/// We must check whether the agent is Android because composition events
/// behave differently between iOS and Android.
bool _isAndroid(DomAdapter? dom) {
  final userAgent = dom != null ? dom.getUserAgent() : '';
  return _androidRegExp.hasMatch(userAgent.toLowerCase());
}

/// Provide this token to control if form directives buffer IME input until
/// the "compositionend" event occurs.
// ignore: constant_identifier_names
const InjectionToken<bool> COMPOSITION_BUFFER_MODE = InjectionToken<bool>('CompositionEventMode');

/// The default [ControlValueAccessor] for writing a value and listening to
/// changes on input elements. The accessor is used by the
/// `FormControlDirective`, `FormControlName`, and `NgModel` directives.
///
/// ```html
/// <input type="text" [formControl]="firstNameControl">
/// ```
///
/// This value accessor is used by default for `<input type="text">` and
/// `<textarea>` elements, but you could also use it for custom components
/// that have similar behavior and do not require special processing. In
/// order to attach the default value accessor to a custom element, add the
/// `ngDefaultControl` attribute as shown below.
///
/// ```html
/// <custom-input-component ngDefaultControl [(ngModel)]="value"></custom-input-component>
/// ```
@Directive(
  selector:
      'input:not([type=checkbox]):not([ngNoCva])[formControlName],textarea:not([ngNoCva])[formControlName],input:not([type=checkbox]):not([ngNoCva])[formControl],textarea:not([ngNoCva])[formControl],input:not([type=checkbox]):not([ngNoCva])[ngModel],textarea:not([ngNoCva])[ngModel],[ngDefaultControl]',
  host: {
    '(input)': 'handleInput(\$event.target?.value)',
    '(blur)': 'onTouched()',
    '(compositionstart)': 'compositionStart()',
    '(compositionend)': 'compositionEnd(\$event.target?.value)',
  },
  providers: [DEFAULT_VALUE_ACCESSOR],
)
class DefaultValueAccessor extends BaseControlValueAccessor {
  /// Must be created in an injection context of the host element; the
  /// optional [COMPOSITION_BUFFER_MODE] token decides whether IME input is
  /// buffered (default: buffered except on Android).
  DefaultValueAccessor() : super() {
    _compositionMode = inject<bool?>(COMPOSITION_BUFFER_MODE, optional: true) ??
        !_isAndroid(inject<DomAdapter?>(DomAdapter, optional: true));
  }

  late final bool _compositionMode;

  /// Whether the user is creating a composition string (IME events).
  bool _composing = false;

  /// Sets the "value" property on the input element.
  @override
  void writeValue(Object? value) {
    final normalizedValue = value ?? '';
    setProperty('value', normalizedValue);
  }

  /// Handles the `input` event (Angular's `_handleInput`).
  void handleInput(Object? value) {
    if (!_compositionMode || (_compositionMode && !_composing)) {
      onChange(value);
    }
  }

  /// Handles the `compositionstart` event (Angular's `_compositionStart`).
  void compositionStart() {
    _composing = true;
  }

  /// Handles the `compositionend` event (Angular's `_compositionEnd`).
  void compositionEnd(Object? value) {
    _composing = false;
    if (_compositionMode) onChange(value);
  }
}
