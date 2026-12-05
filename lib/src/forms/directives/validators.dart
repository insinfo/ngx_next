// Port of angular/packages/forms/src/directives/validators.ts.
import '../../common/util/js.dart' show jsParseFloat, jsParseInt, jsToString;
import '../../core/authoring.dart' show booleanAttribute;
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/signals/signals.dart';
import '../model/model.dart';
import '../validators.dart';

/// Defines the map of errors returned from failed validation checks.
typedef ValidationErrors = Map<String, Object?>;

/// A function that receives a control and synchronously returns a map of
/// validation errors if present, otherwise null.
typedef ValidatorFn = ValidationErrors? Function(AbstractControl<Object?> control);

/// A function that receives a control and returns a `Future<ValidationErrors?>`
/// or a `Stream<ValidationErrors?>` that emits validation errors if present,
/// otherwise null (Angular: `Promise | Observable`).
typedef AsyncValidatorFn = Object Function(AbstractControl<Object?> control);

/// An interface implemented by classes that perform synchronous validation.
///
/// ```dart
/// @Directive(
///   selector: '[customValidator]',
///   providers: [ExistingProvider(NG_VALIDATORS, CustomValidatorDirective, multi: true)],
/// )
/// class CustomValidatorDirective with Validator {
///   @override
///   ValidationErrors? validate(AbstractControl<Object?> control) => {'custom': true};
/// }
/// ```
abstract mixin class Validator {
  /// Method that performs synchronous validation against the provided
  /// control. Returns a map of validation errors if validation fails,
  /// otherwise null.
  ValidationErrors? validate(AbstractControl<Object?> control);

  /// Registers a callback function to call when the validator inputs change.
  /// Optional in Angular: the default does nothing.
  void registerOnValidatorChange(void Function() fn) {}
}

/// An interface implemented by classes that perform asynchronous
/// validation.
///
/// (In Angular `AsyncValidator extends Validator` with a covariant return
/// type; Dart does not allow narrowing `ValidationErrors?` to
/// `Future | Stream`, so it is a separate interface.)
abstract mixin class AsyncValidator {
  /// Method that performs async validation against the provided control.
  /// Returns a `Future` or a `Stream` that emits validation errors if
  /// validation fails, otherwise null.
  Object validate(AbstractControl<Object?> control);

  /// Registers a callback function to call when the validator inputs change.
  void registerOnValidatorChange(void Function() fn) {}
}

num _toInteger(Object? value) => value is num ? value : jsParseInt(jsToString(value), 10);

num _toFloat(Object? value) => value is num ? value : jsParseFloat(jsToString(value));

/// A base class for Validator-based Directives. The class contains common
/// logic shared across such Directives.
///
/// For internal use only, this class is not intended for use outside of the
/// Forms package.
abstract class AbstractValidatorDirective with Validator implements OnChanges {
  ValidatorFn _validator = nullValidator;
  void Function()? _onChange;

  /// A flag that tracks whether this validator is enabled.
  ///
  /// Marking it `internal` (vs `private`), so that it can be used in host
  /// bindings of directive classes that extend this base class (Angular's
  /// `_enabled`).
  bool? get validatorEnabled => _enabledReactive();
  final WritableSignal<bool?> _enabledReactive = signal<bool?>(null);

  /// Name of an input that matches directive selector attribute (e.g.
  /// `minlength` for `MinLengthDirective`). An input with a given name might
  /// contain configuration information (like `minlength='10'`) or a flag
  /// that indicates whether validator should be enabled (like
  /// `[required]='false'`).
  String get inputName;

  /// Creates an instance of a validator (specific to a directive that
  /// extends this base class).
  ValidatorFn createValidator(Object? input);

  /// Performs the necessary input normalization based on a specific logic of
  /// a Directive. For example, the function might be used to convert string-
  /// based representation of the `minlength` input to an integer value that
  /// can later be used in the `Validators.minLength` validator.
  Object? normalizeInput(Object? input);

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    final change = changes[inputName];
    if (change != null) {
      final input = normalizeInput(change.currentValue);
      final enabled = this.enabled(input);
      _enabledReactive.set(enabled);
      _validator = enabled ? createValidator(input) : nullValidator;
      _onChange?.call();
    }
  }

  @override
  ValidationErrors? validate(AbstractControl<Object?> control) => _validator(control);

  @override
  void registerOnValidatorChange(void Function() fn) {
    _onChange = fn;
  }

  /// Determines whether this validator should be active or not based on an
  /// input. Base class implementation checks whether an input is defined (if
  /// the value is different from `null`). Inherited classes can override
  /// this function to provide customized behavior.
  bool enabled(Object? input) => input != null;
}

/// Provider which adds [MaxValidator] to the [NG_VALIDATORS] multi-provider
/// list.
// ignore: constant_identifier_names
const Provider MAX_VALIDATOR = ExistingProvider(NG_VALIDATORS, MaxValidator, multi: true);

/// A directive which installs the [MaxValidator] for any `formControlName`,
/// `formControl`, or control with `ngModel` that also has a `max` attribute.
///
/// ```html
/// <input type="number" ngModel max="4">
/// ```
@Directive(
  selector:
      'input[type=number][max][formControlName],input[type=number][max][formControl],input[type=number][max][ngModel]',
  providers: [MAX_VALIDATOR],
  host: {'[attr.max]': 'validatorEnabled == true ? max : null'},
)
class MaxValidator extends AbstractValidatorDirective {
  /// Tracks changes to the max bound to this directive (a number or a
  /// numeric string).
  @Input()
  Object? max;

  @override
  String get inputName => 'max';

  @override
  Object? normalizeInput(Object? input) => _toFloat(input);

  @override
  ValidatorFn createValidator(Object? input) => maxValidator(input! as num);
}

/// Provider which adds [MinValidator] to the [NG_VALIDATORS] multi-provider
/// list.
// ignore: constant_identifier_names
const Provider MIN_VALIDATOR = ExistingProvider(NG_VALIDATORS, MinValidator, multi: true);

/// A directive which installs the [MinValidator] for any `formControlName`,
/// `formControl`, or control with `ngModel` that also has a `min` attribute.
@Directive(
  selector:
      'input[type=number][min][formControlName],input[type=number][min][formControl],input[type=number][min][ngModel]',
  providers: [MIN_VALIDATOR],
  host: {'[attr.min]': 'validatorEnabled == true ? min : null'},
)
class MinValidator extends AbstractValidatorDirective {
  /// Tracks changes to the min bound to this directive.
  @Input()
  Object? min;

  @override
  String get inputName => 'min';

  @override
  Object? normalizeInput(Object? input) => _toFloat(input);

  @override
  ValidatorFn createValidator(Object? input) => minValidator(input! as num);
}

/// Provider which adds [RequiredValidator] to the [NG_VALIDATORS]
/// multi-provider list.
// ignore: constant_identifier_names
const Provider REQUIRED_VALIDATOR = ExistingProvider(NG_VALIDATORS, RequiredValidator, multi: true);

/// Provider which adds [CheckboxRequiredValidator] to the [NG_VALIDATORS]
/// multi-provider list.
// ignore: constant_identifier_names
const Provider CHECKBOX_REQUIRED_VALIDATOR = ExistingProvider(NG_VALIDATORS, CheckboxRequiredValidator, multi: true);

/// A directive that adds the `required` validator to any controls marked
/// with the `required` attribute. The directive is provided with the
/// [NG_VALIDATORS] multi-provider list.
///
/// ```html
/// <input name="fullName" ngModel required>
/// ```
@Directive(
  selector:
      ':not([type=checkbox])[required][formControlName],:not([type=checkbox])[required][formControl],:not([type=checkbox])[required][ngModel]',
  providers: [REQUIRED_VALIDATOR],
  host: {'[attr.required]': 'validatorEnabled == true ? "" : null'},
)
class RequiredValidator extends AbstractValidatorDirective {
  /// Tracks changes to the required attribute bound to this directive
  /// (a `bool` or an attribute string).
  @Input()
  Object? required;

  @override
  String get inputName => 'required';

  @override
  Object? normalizeInput(Object? input) => booleanAttribute(input);

  @override
  ValidatorFn createValidator(Object? input) => requiredValidator;

  @override
  bool enabled(Object? input) => input == true;
}

/// A Directive that adds the `required` validator to checkbox controls
/// marked with the `required` attribute.
///
/// ```html
/// <input type="checkbox" name="active" ngModel required>
/// ```
@Directive(
  selector:
      'input[type=checkbox][required][formControlName],input[type=checkbox][required][formControl],input[type=checkbox][required][ngModel]',
  providers: [CHECKBOX_REQUIRED_VALIDATOR],
  host: {'[attr.required]': 'validatorEnabled == true ? "" : null'},
)
class CheckboxRequiredValidator extends RequiredValidator {
  @override
  ValidatorFn createValidator(Object? input) => requiredTrueValidator;
}

/// Provider which adds [EmailValidator] to the [NG_VALIDATORS]
/// multi-provider list.
// ignore: constant_identifier_names
const Provider EMAIL_VALIDATOR = ExistingProvider(NG_VALIDATORS, EmailValidator, multi: true);

/// A directive that adds the `email` validator to controls marked with the
/// `email` attribute.
///
/// ```html
/// <input type="email" name="email" ngModel email>
/// <input type="email" name="email" ngModel email="true">
/// <input type="email" name="email" ngModel [email]="true">
/// ```
@Directive(
  selector: '[email][formControlName],[email][formControl],[email][ngModel]',
  providers: [EMAIL_VALIDATOR],
)
class EmailValidator extends AbstractValidatorDirective {
  /// Tracks changes to the email attribute bound to this directive.
  @Input()
  Object? email;

  @override
  String get inputName => 'email';

  @override
  Object? normalizeInput(Object? input) => booleanAttribute(input);

  @override
  ValidatorFn createValidator(Object? input) => emailValidator;

  @override
  bool enabled(Object? input) => input == true;
}

/// Provider which adds [MinLengthValidator] to the [NG_VALIDATORS]
/// multi-provider list.
// ignore: constant_identifier_names
const Provider MIN_LENGTH_VALIDATOR = ExistingProvider(NG_VALIDATORS, MinLengthValidator, multi: true);

/// A directive that adds minimum length validation to controls marked with
/// the `minlength` attribute.
///
/// ```html
/// <input name="firstName" ngModel minlength="4">
/// ```
@Directive(
  selector: '[minlength][formControlName],[minlength][formControl],[minlength][ngModel]',
  providers: [MIN_LENGTH_VALIDATOR],
  host: {'[attr.minlength]': 'validatorEnabled == true ? minlength : null'},
)
class MinLengthValidator extends AbstractValidatorDirective {
  /// Tracks changes to the minimum length bound to this directive.
  @Input()
  Object? minlength;

  @override
  String get inputName => 'minlength';

  @override
  Object? normalizeInput(Object? input) => _toInteger(input);

  @override
  ValidatorFn createValidator(Object? input) => minLengthValidator(input! as num);
}

/// Provider which adds [MaxLengthValidator] to the [NG_VALIDATORS]
/// multi-provider list.
// ignore: constant_identifier_names
const Provider MAX_LENGTH_VALIDATOR = ExistingProvider(NG_VALIDATORS, MaxLengthValidator, multi: true);

/// A directive that adds maximum length validation to controls marked with
/// the `maxlength` attribute.
///
/// ```html
/// <input name="firstName" ngModel maxlength="25">
/// ```
@Directive(
  selector: '[maxlength][formControlName],[maxlength][formControl],[maxlength][ngModel]',
  providers: [MAX_LENGTH_VALIDATOR],
  host: {'[attr.maxlength]': 'validatorEnabled == true ? maxlength : null'},
)
class MaxLengthValidator extends AbstractValidatorDirective {
  /// Tracks changes to the maximum length bound to this directive.
  @Input()
  Object? maxlength;

  @override
  String get inputName => 'maxlength';

  @override
  Object? normalizeInput(Object? input) => _toInteger(input);

  @override
  ValidatorFn createValidator(Object? input) => maxLengthValidator(input! as num);
}

/// Provider which adds [PatternValidator] to the [NG_VALIDATORS]
/// multi-provider list.
// ignore: constant_identifier_names
const Provider PATTERN_VALIDATOR = ExistingProvider(NG_VALIDATORS, PatternValidator, multi: true);

/// A directive that adds regex pattern validation to controls marked with
/// the `pattern` attribute. The regex must match the entire control value.
///
/// ```html
/// <input name="firstName" ngModel pattern="[a-zA-Z ]*">
/// ```
@Directive(
  selector: '[pattern][formControlName],[pattern][formControl],[pattern][ngModel]',
  providers: [PATTERN_VALIDATOR],
  host: {'[attr.pattern]': 'validatorEnabled == true ? patternAttribute : null'},
)
class PatternValidator extends AbstractValidatorDirective {
  /// Tracks changes to the pattern bound to this directive (a `String` or a
  /// [RegExp]).
  @Input()
  Object? pattern;

  /// The `pattern` attribute value (`String(pattern)` in JavaScript: a
  /// [RegExp] renders as `/source/flags`).
  String? get patternAttribute {
    final p = pattern;
    return p == null ? null : (p is RegExp ? regExpToJsString(p) : jsToString(p));
  }

  @override
  String get inputName => 'pattern';

  @override
  Object? normalizeInput(Object? input) => input;

  @override
  ValidatorFn createValidator(Object? input) => patternValidator(input);
}
