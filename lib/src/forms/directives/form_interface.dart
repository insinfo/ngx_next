// Port of angular/packages/forms/src/directives/form_interface.ts.
import '../model/model.dart';
import 'abstract_form_group_directive.dart';
import 'ng_control.dart';

/// An interface implemented by `FormGroupDirective` and `NgForm` directives.
///
/// Only used by the `ReactiveFormsModule` and `FormsModule`.
abstract interface class Form {
  /// Add a control to this form.
  void addControl(covariant NgControl dir);

  /// Remove a control from this form.
  void removeControl(covariant NgControl dir);

  /// The control directive from which to get the `FormControl`.
  FormControl<Object?>? getControl(covariant NgControl dir);

  /// Add a group of controls to this form.
  void addFormGroup(covariant AbstractFormGroupDirective dir);

  /// Remove a group of controls to this form.
  void removeFormGroup(covariant AbstractFormGroupDirective dir);

  /// The `FormGroup` associated with a particular `AbstractFormGroupDirective`,
  /// or null while it is not registered yet (Angular's `<FormGroup>` cast of
  /// `form.get(path)`, which may be `null` at runtime).
  FormGroup? getFormGroup(covariant AbstractFormGroupDirective dir);

  /// Update the model for a particular control with a new value.
  void updateModel(covariant NgControl dir, Object? value);
}
