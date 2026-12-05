// Port of angular/packages/core/src/render3/interfaces/control.ts
// (`ɵControlDirectiveHost`).
//
// TODO(forms): this interface belongs to core: Angular's compiler detects
// "control directives" (`ɵngControlCreate`/`ɵngControlUpdate`) and passes a
// host implementing it, so `ngModel`/`formControl`/`formControlName` can bind
// custom form controls (`FormUiControl` components with `value`/`checked`
// models) without a ControlValueAccessor. The ngx compiler/runtime must
// generate the host and call `NgControl.ngControlCreate` once (creation)
// and `NgControl.ngControlUpdate` on every update pass.

/// The host of a control directive (an element with `ngModel`,
/// `formControl`, `formControlName` or `formField`), as provided by the
/// compiled view.
abstract interface class ControlDirectiveHost {
  /// A string that describes this control directive, used for error
  /// messages.
  String get descriptor;

  /// Whether any other directive on the element has an input that matches
  /// this directive's pass-through input declaration.
  bool get hasPassThrough;

  /// A `FormUiControl` instance that this directive is declared on.
  Object? get customControl;

  /// The native DOM element for the host node.
  Object get nativeElement;

  /// Registers a listener that will be called when the custom control's
  /// value changes.
  ///
  /// This abstracts over the fact that different types of custom controls
  /// use different model names (`value` vs `checked`).
  void listenToCustomControlModel(void Function(Object? value) listener);

  /// Registers a listener that will be called when the custom control emits
  /// an output.
  void listenToCustomControlOutput(String outputName, void Function() listener);

  /// Sets the custom control's value.
  void setCustomControlModelInput(Object? value);

  /// Checks if the custom control has an input with the given name.
  bool customControlHasInput(String inputName);

  /// Updates a property binding on all directives on this node, aside from
  /// the control directive itself. Returns whether any directive had such
  /// an input.
  ///
  /// [writePredicate] receives the current value of the input and the
  /// directive instance to decide if the value should be written.
  bool setInputOnDirectives(String inputName, Object? value,
      [bool Function(Object? currentValue, Object directive)? writePredicate]);
}
