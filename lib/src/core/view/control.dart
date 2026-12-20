// Port of angular/packages/core/src/render3/interfaces/control.ts
// (`ɵControlDirectiveHost`) and instructions/control.ts (`ɵɵcontrolCreate`,
// `ɵɵcontrol`, `ControlDirectiveHostImpl`).
//
// A "control directive" is a directive declaring an `ngControlCreate`
// method (Angular's `ɵngControlCreate`, which makes ngtsc install
// `ɵɵControlFeature`): `NgModel`, `FormControlDirective`, `FormControlName`
// and the signal forms `FormField`. When an element binds `[formField]`,
// `[formControl]`, `formControlName` or `ngModel` and a control directive
// matches it, the ngx compiler emits, like Angular's
// `specializeControlProperties` phase:
//  * after the directives of the element are created, an [ElementControlHost]
//    and a call to `ngControlCreate(host)`;
//  * in the update pass, after the element's input bindings, a call to
//    `ngControlUpdate(host)` (skipped in the checkNoChanges pass).
//
// Everything Angular finds at runtime in the first create pass (the control
// directive, the pass-through flag, the custom control and whether its model
// is `value` or `checked`) is known statically by the compiler; the host
// receives the result and small generated closures for the custom control's
// model/outputs and for the inputs of the element's other directives.
import 'view.dart' show View, isInCheckNoChangesMode, ngDevModeEnabled;

/// Interface provided by the runtime to directives that act as form
/// controls, as the argument to their `ngControlCreate` and
/// `ngControlUpdate` lifecycle hooks (Angular's `ɵControlDirectiveHost`).
///
/// A control directive may declare a pass-through input name with a static
/// constant `ngControlPassThroughInput` (Angular's `ControlDirectiveHost<'x'>`
/// type argument): when another directive of the element has an input with
/// that name, [hasPassThrough] is true.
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
  ///
  /// This abstracts over the fact that different types of custom controls
  /// use different model names (`value` vs `checked`).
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

/// A control directive, as seen by the components created outside a template
/// (`inputBinding('formField', ...)`): the compiler finds the hooks of the
/// directives of templates by itself.
abstract interface class ControlDirective {
  /// The pass-through input of the directive (see [ControlDirectiveHost]).
  String? get controlPassThroughInput;

  void ngControlCreate(ControlDirectiveHost host);
  void ngControlUpdate(ControlDirectiveHost host);
}

/// Writes input [inputName] of the element's directives other than the
/// control directive (generated per element; see
/// [ControlDirectiveHost.setInputOnDirectives]).
typedef ControlInputsWriter = bool Function(
    String inputName, Object? value, bool Function(Object? currentValue, Object directive)? writePredicate);

/// The [ControlDirectiveHost] of an element of a compiled view (Angular's
/// `ControlDirectiveHostImpl`), created by generated code.
final class ElementControlHost implements ControlDirectiveHost {
  ElementControlHost(
    this.view,
    this.nativeElement, {
    required this.descriptor,
    this.hasPassThrough = false,
    this.customControl,
    this.customControlInputs = const {},
    void Function(void Function(Object? value) listener)? listenModel,
    void Function(String outputName, void Function() listener)? listenOutput,
    void Function(Object? value)? setModel,
    ControlInputsWriter? setInputs,
  })  : _listenModel = listenModel,
        _listenOutput = listenOutput,
        _setModel = setModel,
        _setInputs = setInputs;

  /// The view declaring the element.
  final View view;

  @override
  final Object nativeElement;

  @override
  final String descriptor;

  @override
  final bool hasPassThrough;

  @override
  final Object? customControl;

  /// Public input names of the custom control.
  final Set<String> customControlInputs;

  final void Function(void Function(Object? value) listener)? _listenModel;
  final void Function(String outputName, void Function() listener)? _listenOutput;
  final void Function(Object? value)? _setModel;
  final ControlInputsWriter? _setInputs;

  @override
  void listenToCustomControlModel(void Function(Object? value) listener) {
    final listen = _listenModel;
    if (listen == null) throw StateError('$descriptor has no custom form control.');
    listen(listener);
  }

  @override
  void listenToCustomControlOutput(String outputName, void Function() listener) {
    final listen = _listenOutput;
    if (listen == null) throw StateError('$descriptor has no custom form control.');
    listen(outputName, listener);
  }

  @override
  void setCustomControlModelInput(Object? value) {
    final set = _setModel;
    if (set == null) throw StateError('$descriptor has no custom form control.');
    set(value);
  }

  @override
  bool customControlHasInput(String inputName) => customControlInputs.contains(inputName);

  @override
  bool setInputOnDirectives(String inputName, Object? value,
          [bool Function(Object? currentValue, Object directive)? writePredicate]) =>
      _setInputs?.call(inputName, value, writePredicate) ?? false;
}

/// Whether `ngControlUpdate` runs in the current pass: not in the dev-mode
/// checkNoChanges pass (Angular's `controlUpdateInternal`).
bool get controlUpdatesEnabled => !(ngDevModeEnabled && isInCheckNoChangesMode);
