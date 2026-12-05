// Port of angular/packages/forms/signals/compat/src/api/di.ts.
import '../api/types.dart';

/// A value that can be used for `SignalFormsConfig.classes` to automatically
/// add the `ng-*` status classes from reactive forms.
// ignore: constant_identifier_names
const Map<String, bool Function(FormFieldBinding formField)> NG_STATUS_CLASSES = {
  'ng-touched': _touched,
  'ng-untouched': _untouched,
  'ng-dirty': _dirty,
  'ng-pristine': _pristine,
  'ng-valid': _valid,
  'ng-invalid': _invalid,
  'ng-pending': _pending,
};

bool _touched(FormFieldBinding f) => f.state().touched();
bool _untouched(FormFieldBinding f) => !f.state().touched();
bool _dirty(FormFieldBinding f) => f.state().dirty();
bool _pristine(FormFieldBinding f) => !f.state().dirty();
bool _valid(FormFieldBinding f) => f.state().valid();
bool _invalid(FormFieldBinding f) => f.state().invalid();
bool _pending(FormFieldBinding f) => f.state().pending();
