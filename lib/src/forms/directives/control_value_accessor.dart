// Port of angular/packages/forms/src/directives/control_value_accessor.ts.
import '../../core/di/injector.dart';
import '../../core/render/renderer.dart';
import '../../core/view/view.dart' show ElementRef;

/// Defines an interface that acts as a bridge between the Angular forms API
/// and a native element in the DOM.
///
/// Implement this interface to create a custom form control directive that
/// integrates with Angular forms.
///
/// `setDisabledState` is optional in Angular; here it has a default no-op
/// implementation (use `with ControlValueAccessor` or `extends` to inherit
/// it).
abstract mixin class ControlValueAccessor {
  /// Writes a new value to the element.
  ///
  /// This method is called by the forms API to write to the view when
  /// programmatic changes from model to view are requested.
  void writeValue(Object? obj);

  /// Registers a callback function that is called when the control's value
  /// changes in the UI.
  ///
  /// This method is called by the forms API on initialization to update the
  /// form model when values propagate from the view to the model.
  void registerOnChange(void Function(Object? value) fn);

  /// Registers a callback function that is called by the forms API on
  /// initialization to update the form model on blur.
  void registerOnTouched(void Function() fn);

  /// Function that is called by the forms API when the control status
  /// changes to or from 'DISABLED'. Depending on the status, it enables or
  /// disables the appropriate DOM element.
  void setDisabledState(bool isDisabled) {}
}

/// Base class for all ControlValueAccessor classes defined in Forms
/// package. Contains common logic and utility functions.
///
/// Note: this is an *internal-only* class and should not be extended or
/// used directly in applications code.
class BaseControlValueAccessor with ControlValueAccessor {
  /// Injects the [Renderer] and [ElementRef] of the host element (must run
  /// in an injection context).
  BaseControlValueAccessor()
      : _renderer = inject<Renderer>(Renderer),
        _elementRef = inject<ElementRef<Object>>(ElementRef);

  /// Creates an accessor for an explicit renderer and element.
  BaseControlValueAccessor.withElement(this._renderer, this._elementRef);

  final Renderer _renderer;
  final ElementRef<Object> _elementRef;

  /// The renderer of the host element.
  Renderer get renderer => _renderer;

  /// The host element.
  ElementRef<Object> get elementRef => _elementRef;

  /// The registered callback function called when a change or input event
  /// occurs on the input element.
  void Function(Object? value) onChange = _noopChange;

  /// The registered callback function called when a blur event occurs on the
  /// input element.
  void Function() onTouched = _noop;

  static void _noopChange(Object? _) {}
  static void _noop() {}

  /// Helper method that sets a property on a target element using the
  /// current Renderer implementation.
  void setProperty(String key, Object? value) {
    _renderer.setProperty(_elementRef.nativeElement, key, value);
  }

  /// Registers a function called when the control is touched.
  @override
  void registerOnTouched(void Function() fn) {
    onTouched = fn;
  }

  /// Registers a function called when the control value changes.
  @override
  void registerOnChange(void Function(Object? value) fn) {
    onChange = fn;
  }

  /// Sets the "disabled" property on the range input element.
  @override
  void setDisabledState(bool isDisabled) {
    setProperty('disabled', isDisabled);
  }

  @override
  void writeValue(Object? obj) {}
}

/// Base class for all built-in ControlValueAccessor classes (except
/// DefaultValueAccessor, which is used in case no other CVAs can be found).
/// We use this class to distinguish between default CVA, built-in CVAs and
/// custom CVAs, so that Forms logic can recognize built-in CVAs and treat
/// custom ones with higher priority (when both built-in and custom CVAs are
/// present).
///
/// Note: this is an *internal-only* class and should not be extended or
/// used directly in applications code.
class BuiltInControlValueAccessor extends BaseControlValueAccessor {
  BuiltInControlValueAccessor();
  BuiltInControlValueAccessor.withElement(super.renderer, super.elementRef) : super.withElement();
}

/// Used to provide a [ControlValueAccessor] for form controls (a multi
/// provider).
///
/// See `DefaultValueAccessor` for how to implement one.
// TODO(core): forms directives declare `ExistingProvider(NG_VALUE_ACCESSOR,
// X, multi: true)` (and `ExistingProvider(NgControl | ControlContainer, X)`);
// NodeInjector resolves directive providers in an isolated
// EnvironmentInjector whose `useExisting` lookups cannot reach the
// element's directives, so these providers fail at runtime until NodeInjector
// resolves `useExisting`/factories against the node injector (Angular's
// semantics).
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> NG_VALUE_ACCESSOR = InjectionToken<List<Object?>>('NgValueAccessor');
