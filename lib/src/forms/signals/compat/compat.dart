/// Signal forms interop with reactive (classic) forms: port of
/// `@angular/forms/signals/compat` (Angular v22).
///
/// * [compatForm] creates a signal form whose model may hold classic
///   controls (their fields expose the control through
///   [CompatFieldState.control]);
/// * [SignalFormControl] is a classic `FormControl` backed by a signal form;
/// * [extractValue] unwraps a field tree into its raw value;
/// * [CompatValidationError] exposes classic validation errors to signal
///   forms;
/// * [NG_STATUS_CLASSES] adds the classic `ng-*` status classes to
///   `[formField]` hosts (see `provideSignalFormsConfig`).
library;

export 'compat_field_state.dart' show CompatFieldState;
export 'compat_form.dart' show compatForm;
export 'di.dart' show NG_STATUS_CLASSES;
export 'extract.dart' show extractValue, ExtractFilter;
export 'signal_form_control.dart' show SignalFormControl;
export 'validation_errors.dart' show CompatValidationError;
