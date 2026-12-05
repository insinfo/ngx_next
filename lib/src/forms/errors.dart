// Port of angular/packages/forms/src/errors.ts,
// src/directives/reactive_errors.ts, src/directives/template_driven_errors.ts
// and src/directives/error_examples.ts.
import '../common/errors.dart' show RuntimeError, formatRuntimeError;
import 'model/model.dart' show AbstractControl, FormArray, FormGroup;

export '../common/errors.dart' show RuntimeError;

/// Error codes of `@angular/forms` (`RuntimeErrorCode`). Negative codes have
/// an error guide on angular.dev.
abstract final class FormsErrorCode {
  // Structure validation errors (10xx).
  static const int noControls = 1000;
  static const int missingControl = 1001;
  static const int missingControlValue = -1002;

  // Reactive Forms errors (1050-1099).
  static const int formControlNameMissingParent = 1050;
  static const int formControlNameInsideModelGroup = 1051;
  static const int formGroupMissingInstance = 1052;
  static const int formGroupNameMissingParent = 1053;
  static const int formArrayNameMissingParent = 1054;
  static const int formControlNameMissingControl = -1055;

  // Validators errors (1100-1999).
  static const int wrongValidatorReturnType = -1101;

  // Value Accessor Errors (1200-1299).
  static const int ngValueAccessorNotProvided = 1200;
  static const int compareWithNotAFn = 1201;
  static const int nameAndFormControlNameMustMatch = 1202;
  static const int ngMissingValueAccessor = -1203;

  // Template-driven forms errors (1300-1399).
  static const int ngModelInFormGroup = 1350;
  static const int ngModelInFormGroupName = 1351;
  static const int ngModelWithoutName = 1352;
  static const int ngModelGroupInFormGroup = 1353;
  static const int ngModelInChildComponent = -1354;
}

// ---------------------------------------------------------------------------
// error_examples.ts
// ---------------------------------------------------------------------------

const String formControlNameExample = '''

  <div [formGroup]="myGroup">
    <input formControlName="firstName">
  </div>

  In your class:

  this.myGroup = new FormGroup({
      firstName: new FormControl()
  });''';

const String formGroupNameExample = '''

  <div [formGroup]="myGroup">
      <div formGroupName="person">
        <input formControlName="firstName">
      </div>
  </div>

  In your class:

  this.myGroup = new FormGroup({
      person: new FormGroup({ firstName: new FormControl() })
  });''';

const String formArrayNameExample = '''

  <div [formGroup]="myGroup">
    <div formArrayName="cities">
      <div *ngFor="let city of cityArray.controls; index as i">
        <input [formControlName]="i">
      </div>
    </div>
  </div>

  In your class:

  this.cityArray = new FormArray([new FormControl('SF')]);
  this.myGroup = new FormGroup({
    cities: this.cityArray
  });''';

const String ngModelGroupExample = '''

  <form>
      <div ngModelGroup="person">
        <input [(ngModel)]="person.name" name="firstName">
      </div>
  </form>''';

const String ngModelWithFormGroupExample = '''

  <div [formGroup]="myGroup">
      <input formControlName="firstName">
      <input [(ngModel)]="showMoreControls" [ngModelOptions]="{standalone: true}">
  </div>
''';

// ---------------------------------------------------------------------------
// reactive_errors.ts
// ---------------------------------------------------------------------------

RuntimeError controlParentException(Object? nameOrIndex) => RuntimeError(
    FormsErrorCode.formControlNameMissingParent,
    '''
formControlName must be used with a parent formGroup or formArray directive. You'll want to add a formGroup/formArray
      directive and pass it an existing FormGroup/FormArray instance (you can create one in your class).

      ${_describeFormControl(nameOrIndex)}

    Example:

    $formControlNameExample''');

String _describeFormControl(Object? nameOrIndex) {
  if (nameOrIndex == null || nameOrIndex == '') return '';
  final valueType = nameOrIndex is String ? 'name' : 'index';
  return 'Affected Form Control $valueType: "$nameOrIndex"';
}

RuntimeError ngModelGroupException() => RuntimeError(
    FormsErrorCode.formControlNameInsideModelGroup,
    '''
formControlName cannot be used with an ngModelGroup parent. It is only compatible with parents
      that also have a "form" prefix: formGroupName, formArrayName, or formGroup.

      Option 1:  Update the parent to be formGroupName (reactive form strategy)

      $formGroupNameExample

      Option 2: Use ngModel instead of formControlName (template-driven strategy)

      $ngModelGroupExample''');

RuntimeError groupParentException() => RuntimeError(
    FormsErrorCode.formGroupNameMissingParent,
    '''
formGroupName must be used with a parent formGroup directive.  You'll want to add a formGroup
    directive and pass it an existing FormGroup instance (you can create one in your class).

    Example:

    $formGroupNameExample''');

RuntimeError arrayParentException() => RuntimeError(
    FormsErrorCode.formArrayNameMissingParent,
    '''
formArrayName must be used with a parent formGroup directive.  You'll want to add a formGroup
      directive and pass it an existing FormGroup instance (you can create one in your class).

      Example:

      $formArrayNameExample''');

const String disabledAttrWarning = '''

  It looks like you're using the disabled attribute with a reactive form directive. If you set disabled to true
  when you set up this control in your component class, the disabled attribute will actually be set in the DOM for
  you. We recommend using this approach to avoid 'changed after checked' errors.

  Example:
  // Specify the `disabled` property at control creation time:
  form = new FormGroup({
    first: new FormControl({value: 'Nancy', disabled: true}, Validators.required),
    last: new FormControl('Drew', Validators.required)
  });

  // Controls can also be enabled/disabled after creation:
  form.get('first')?.enable();
  form.get('last')?.disable();
''';

const String asyncValidatorsDroppedWithOptsWarning = '''

  It looks like you're constructing using a FormControl with both an options argument and an
  async validators argument. Mixing these arguments will cause your async validators to be dropped.
  You should either put all your validators in the options object, or in separate validators
  arguments. For example:

  // Using validators arguments
  fc = new FormControl(42, Validators.required, myAsyncValidator);

  // Using AbstractControlOptions
  fc = new FormControl(42, {validators: Validators.required, asyncValidators: myAV});

  // Do NOT mix them: async validators will be dropped!
  fc = new FormControl(42, {validators: Validators.required}, /* Oops! */ myAsyncValidator);
''';

/// Major version used in the ngModel deprecation link (Angular's
/// `VERSION.major` of the ported release).
const String _angularMajorVersion = '22';

String ngModelWarning(String directiveName) => '''

  It looks like you're using ngModel on the same form field as $directiveName.
  Support for using the ngModel input property and ngModelChange event with
  reactive form directives has been deprecated in Angular v6 and will be removed
  in a future version of Angular.

  For more information on this, see our API docs here:
  https://v$_angularMajorVersion.angular.dev/api/forms/${directiveName == 'formControl' ? 'FormControlDirective' : 'FormControlName'}
  ''';

String _describeKey(bool isFormGroup, Object key) => isFormGroup ? "with name: '$key'" : 'at index: $key';

String noControlsError(bool isFormGroup) => '''

    There are no form controls registered with this ${isFormGroup ? 'group' : 'array'} yet. If you're using ngModel,
    you may want to check next tick (e.g. use setTimeout).
  ''';

String missingControlError(bool isFormGroup, Object key) => 'Cannot find form control ${_describeKey(isFormGroup, key)}';

String missingControlValueError(bool isFormGroup, Object key) =>
    'Must supply a value for form control ${_describeKey(isFormGroup, key)}';

// ---------------------------------------------------------------------------
// template_driven_errors.ts
// ---------------------------------------------------------------------------

RuntimeError modelParentException() => RuntimeError(
    FormsErrorCode.ngModelInFormGroup,
    '''

    ngModel cannot be used to register form controls with a parent formGroup directive.  Try using
    formGroup's partner directive "formControlName" instead.  Example:

    $formControlNameExample

    Or, if you'd like to avoid registering this form control, indicate that it's standalone in ngModelOptions:

    Example:

    $ngModelWithFormGroupExample''');

RuntimeError formGroupNameException() => RuntimeError(
    FormsErrorCode.ngModelInFormGroupName,
    '''

    ngModel cannot be used to register form controls with a parent formGroupName or formArrayName directive.

    Option 1: Use formControlName instead of ngModel (reactive strategy):

    $formGroupNameExample

    Option 2:  Update ngModel's parent be ngModelGroup (template-driven strategy):

    $ngModelGroupExample''');

String ngModelInChildComponentWarning(String containerTypeName) => formatRuntimeError(
    FormsErrorCode.ngModelInChildComponent,
    'ngModel on a form control inside a child component cannot register with the $containerTypeName in the '
    'parent component because @Host() stops injection at the component boundary. '
    'To register this control with the parent form, add viewProviders to the child component: '
    '@Component({ ..., viewProviders: [{ provide: ControlContainer, useExisting: $containerTypeName }] }). '
    'Or, to opt out of form registration, use [ngModelOptions]="{standalone: true}".');

RuntimeError missingNameException() => RuntimeError(
    FormsErrorCode.ngModelWithoutName,
    '''
If ngModel is used within a form tag, either the name attribute must be set or the form
    control must be defined as 'standalone' in ngModelOptions.

    Example 1: <input [(ngModel)]="person.firstName" name="first">
    Example 2: <input [(ngModel)]="person.firstName" [ngModelOptions]="{standalone: true}">''');

RuntimeError modelGroupParentException() => RuntimeError(
    FormsErrorCode.ngModelGroupInFormGroup,
    '''

    ngModelGroup cannot be used with a parent formGroup directive.

    Option 1: Use formGroupName instead of ngModelGroup (reactive strategy):

    $formGroupNameExample

    Option 2:  Use a regular form tag instead of the formGroup directive (template-driven strategy):

    $ngModelGroupExample''');

/// The message of NG01055 (`FORM_CONTROL_NAME_MISSING_CONTROL`): no control
/// is registered at [path] of [form].
String missingControlForPathError(AbstractControl<Object?> form, List<String> path) {
  final parent = path.length > 1 ? form.get(path.sublist(0, path.length - 1)) : form;
  final List<String> siblingKeys;
  if (parent is FormGroup) {
    siblingKeys = parent.controls.keys.toList();
  } else if (parent is FormArray) {
    siblingKeys = <String>[for (var i = 0; i < parent.length; i++) '$i'];
  } else {
    siblingKeys = const <String>[];
  }
  final siblings = siblingKeys.isNotEmpty
      ? 'Controls that do exist at this level: ${siblingKeys.join(', ')}.'
      : 'No controls are registered at this level.';
  return "Cannot find control with path: '${path.join(' -> ')}'. $siblings";
}
