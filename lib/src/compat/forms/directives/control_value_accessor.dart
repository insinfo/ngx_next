// Ported from ngforms 5.0.0-dev.3
// `lib/src/directives/control_value_accessor.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/di/injector.dart' show InjectionToken;
import '../../../core/metadata.dart' show HostListener;

/// A bridge between a control and a native element.
///
/// A `ControlValueAccessor` abstracts the operations of writing a new value to a
/// DOM element representing an input control.
///
/// Please see `DefaultValueAccessor` for more information.
abstract class ControlValueAccessor<T> {
  /// Write a new value to the element.
  void writeValue(T obj);

  /// Set the function to be called when the control receives a change event.
  ///
  /// NOTE: This function should only be called by view (i.e. user-initiated)
  /// changes. Incorrect implementation of [registerOnChange] will cause issues
  /// such as the control incorrectly being marked as dirty from a model update.
  void registerOnChange(ChangeFunction<T> f);

  /// Set the function to be called when the control is touched.
  ///
  /// A control's touched state is most commonly used to determine whether or
  /// not to show a validation error (for example, many forms would not want to
  /// show a required field as having an error before it's been interacted
  /// with).
  ///
  /// Idiomatically, the control is considered touched once it has received a
  /// blur event. Certain controls, such as a dropdown select, may want to
  /// consider the control as touched if the user has opened and then closed the
  /// list of options.
  ///
  /// See [TouchHandler] for the default idiomatic implementation.
  void registerOnTouched(TouchFunction f);

  /// This function is called when the control status changes to or
  /// from "DISABLED".
  ///
  /// Depending on the value, it will enable or disable the
  /// appropriate DOM element.
  void onDisabledChanged(bool isDisabled);
}

/// Used to provide a [ControlValueAccessor] for form controls.
///
/// See `DefaultValueAccessor` for how to implement one.
///
/// A multi token: every provider of it must be a multi provider (in ngx_next
/// core terms, `ExistingProvider(ngValueAccessor, MyAccessor, multi: true)`).
// TODO(compat): declare it as
// `MultiToken<ControlValueAccessor<dynamic>>('NgValueAccessor')` once the
// compat core (lib/compat/ngdart) provides `MultiToken` as a subtype of
// `InjectionToken<List<T>>`, so `ExistingProvider.forToken(ngValueAccessor,
// X)` of AngularDart code registers a multi provider. The type argument keeps
// it distinct from Angular's `NG_VALUE_ACCESSOR`
// (`InjectionToken<List<Object?>>('NgValueAccessor')`, lib/src/forms).
const InjectionToken<List<ControlValueAccessor<dynamic>>> ngValueAccessor =
    InjectionToken<List<ControlValueAccessor<dynamic>>>('NgValueAccessor');

/// Type of the function to be called when the control receives a change event.
typedef ChangeFunction<T> = dynamic Function(T value, {String rawValue});

/// Type of the function to be called when the control receives a touch event.
typedef TouchFunction = dynamic Function();

/// A mixin to add touch support to a [ControlValueAccessor].
///
/// **NOTE**: This will add a [HostListener] on the `blur` event.
// TODO(compat): the ngx compiler only reads the member metadata of the
// directive class itself, not of its superclasses and mixins (AngularDart
// merges them). Until it does, directives using this mixin must also declare
// `host: {'(blur)': 'touchHandler()'}` (the built-in accessors do).
mixin class TouchHandler {
  // TODO(alorenzen): Make this private.
  // ignore: prefer_function_declarations_over_variables
  TouchFunction onTouched = () {};

  @HostListener('blur')
  void touchHandler() {
    onTouched();
  }

  /// Set the function to be called when the control receives a touch event.
  void registerOnTouched(TouchFunction fn) {
    onTouched = fn;
  }
}

/// A mixin to add change handler registration to a [ControlValueAccessor].
///
/// **NOTE**: It is expected that all subclasses will implement their own
/// [HostListener] to actually call the [onChange] callback..
mixin class ChangeHandler<T> {
  // ignore: prefer_function_declarations_over_variables
  ChangeFunction<T> onChange = (T _, {String? rawValue}) {};

  /// Set the function to be called when the control receives a change event.
  void registerOnChange(ChangeFunction<T> fn) {
    onChange = fn;
  }
}
