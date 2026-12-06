// Ported from ngforms 5.0.0-dev.3 `lib/src/directives/ng_control.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../model.dart' show Control;
import 'abstract_control_directive.dart' show AbstractControlDirective;
import 'control_value_accessor.dart' show ControlValueAccessor;
import 'shared.dart' show composeValidators, selectValueAccessor;
import 'validators.dart' show ValidatorFn;

/// A base class that all control directive extend.
/// It binds a [Control] object to a DOM element.
///
/// Used internally by Angular forms.
abstract class NgControl extends AbstractControlDirective<Control<dynamic>> {
  ControlValueAccessor<dynamic>? valueAccessor;

  final ValidatorFn? validator;

  void viewToModelUpdate(dynamic newValue);

  /// Updates from the view itself.
  ///
  /// Equivalent to the ngModelChange Output.
  Stream<dynamic> get update;

  /// [valueAccessors] are the [ControlValueAccessor]s and [validators] the
  /// `Validator`s / `ValidatorFn`s provided on the element (the values of
  /// the `ngValueAccessor` and `ngValidators` multi providers, typed
  /// `List<Object?>` as ngx_next resolves multi providers).
  NgControl(
    List<Object?>? valueAccessors,
    List<Object?>? validators,
  )   : valueAccessor = selectValueAccessor(valueAccessors),
        validator = composeValidators(validators);
}
