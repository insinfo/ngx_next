// Port of angular/packages/forms/src/directives.ts.
import 'directives/checkbox_value_accessor.dart';
import 'directives/default_value_accessor.dart';
import 'directives/ng_control_status.dart';
import 'directives/ng_form.dart';
import 'directives/ng_model.dart';
import 'directives/ng_model_group.dart';
import 'directives/ng_no_validate_directive.dart';
import 'directives/number_value_accessor.dart';
import 'directives/radio_control_value_accessor.dart';
import 'directives/range_value_accessor.dart';
import 'directives/reactive_directives/form_array_directive.dart';
import 'directives/reactive_directives/form_control_directive.dart';
import 'directives/reactive_directives/form_control_name.dart';
import 'directives/reactive_directives/form_group_directive.dart';
import 'directives/reactive_directives/form_group_name.dart';
import 'directives/select_control_value_accessor.dart';
import 'directives/select_multiple_control_value_accessor.dart';
import 'directives/validators.dart';

/// The directives shared by template-driven and reactive forms (Angular's
/// `SHARED_FORM_DIRECTIVES`, declared by `ɵInternalFormsSharedModule`).
// ignore: constant_identifier_names
const List<Type> SHARED_FORM_DIRECTIVES = <Type>[
  NgNoValidate,
  NgSelectOption,
  NgSelectMultipleOption,
  DefaultValueAccessor,
  NumberValueAccessor,
  RangeValueAccessor,
  CheckboxControlValueAccessor,
  SelectControlValueAccessor,
  SelectMultipleControlValueAccessor,
  RadioControlValueAccessor,
  NgControlStatus,
  NgControlStatusGroup,
  RequiredValidator,
  MinLengthValidator,
  MaxLengthValidator,
  PatternValidator,
  CheckboxRequiredValidator,
  EmailValidator,
  MinValidator,
  MaxValidator,
];

/// The template-driven form directives.
// ignore: constant_identifier_names
const List<Type> TEMPLATE_DRIVEN_DIRECTIVES = <Type>[NgModel, NgModelGroup, NgForm];

/// The reactive form directives.
// ignore: constant_identifier_names
const List<Type> REACTIVE_DRIVEN_DIRECTIVES = <Type>[
  FormControlDirective,
  FormGroupDirective,
  FormArrayDirective,
  FormControlName,
  FormGroupName,
  FormArrayName,
];

/// Angular's `ɵInternalFormsSharedModule`.
// ignore: constant_identifier_names
const List<Type> InternalFormsSharedModule = SHARED_FORM_DIRECTIVES;
