/// ngx_next forms: port of `@angular/forms` (Angular v22).
///
/// * Reactive forms: [FormControl], [FormGroup], [FormRecord], [FormArray],
///   [FormBuilder], [Validators] and the reactive directives
///   (`ReactiveFormsModule`).
/// * Template-driven forms: `NgModel`, `NgModelGroup`, `NgForm`
///   (`FormsModule`).
/// * Signal forms (`@angular/forms/signals`): `form()`, schema rules,
///   validators and the `[formField]` directive.
library;

export 'src/forms/directives.dart'
    show SHARED_FORM_DIRECTIVES, TEMPLATE_DRIVEN_DIRECTIVES, REACTIVE_DRIVEN_DIRECTIVES, InternalFormsSharedModule;
export 'src/forms/directives/abstract_control_directive.dart' show AbstractControlDirective;
export 'src/forms/directives/abstract_form_group_directive.dart' show AbstractFormGroupDirective;
export 'src/forms/directives/checkbox_value_accessor.dart' show CheckboxControlValueAccessor;
export 'src/forms/directives/control_container.dart' show ControlContainer;
export 'src/forms/directives/control_directive_host.dart' show ControlDirectiveHost;
export 'src/forms/directives/control_value_accessor.dart'
    show ControlValueAccessor, BaseControlValueAccessor, BuiltInControlValueAccessor, NG_VALUE_ACCESSOR;
export 'src/forms/directives/default_value_accessor.dart'
    show DefaultValueAccessor, COMPOSITION_BUFFER_MODE, DEFAULT_VALUE_ACCESSOR;
export 'src/forms/directives/form_interface.dart' show Form;
export 'src/forms/directives/ng_control.dart' show NgControl, NG_CONTROL_INTEGRATION_PROVIDER;
export 'src/forms/directives/ng_control_status.dart' show AbstractControlStatus, NgControlStatus, NgControlStatusGroup;
export 'src/forms/directives/ng_form.dart' show NgForm, NgFormOptions;
export 'src/forms/directives/ng_model.dart' show NgModel, NgModelOptions;
export 'src/forms/directives/ng_model_group.dart' show NgModelGroup;
export 'src/forms/directives/ng_no_validate_directive.dart' show NgNoValidate;
export 'src/forms/directives/number_value_accessor.dart' show NumberValueAccessor;
export 'src/forms/directives/radio_control_value_accessor.dart' show RadioControlValueAccessor, RadioControlRegistry;
export 'src/forms/directives/range_value_accessor.dart' show RangeValueAccessor;
export 'src/forms/directives/reactive_directives/abstract_form_directive.dart' show AbstractFormDirective;
export 'src/forms/directives/reactive_directives/form_array_directive.dart' show FormArrayDirective;
export 'src/forms/directives/reactive_directives/form_control_directive.dart'
    show FormControlDirective, NG_MODEL_WITH_FORM_CONTROL_WARNING;
export 'src/forms/directives/reactive_directives/form_control_name.dart' show FormControlName;
export 'src/forms/directives/reactive_directives/form_group_directive.dart' show FormGroupDirective;
export 'src/forms/directives/reactive_directives/form_group_name.dart' show FormGroupName, FormArrayName;
export 'src/forms/directives/reactive_validation_error.dart' show ReactiveValidationError;
export 'src/forms/directives/select_control_value_accessor.dart'
    show SelectControlValueAccessor, NgSelectOption, CompareWithFn;
export 'src/forms/directives/select_multiple_control_value_accessor.dart'
    show SelectMultipleControlValueAccessor, NgSelectMultipleOption;
export 'src/forms/directives/shared.dart'
    show
        CALL_SET_DISABLED_STATE,
        SetDisabledStateOption,
        setDisabledStateDefault,
        FORM_CONTROL_INTEGRATION,
        FormControlIntegration,
        FormParseError;

export 'src/forms/directives/validators.dart'
    show
        ValidationErrors,
        ValidatorFn,
        AsyncValidatorFn,
        Validator,
        AsyncValidator,
        AbstractValidatorDirective,
        MaxValidator,
        MinValidator,
        RequiredValidator,
        CheckboxRequiredValidator,
        EmailValidator,
        MinLengthValidator,
        MaxLengthValidator,
        PatternValidator,
        MAX_VALIDATOR,
        MIN_VALIDATOR,
        REQUIRED_VALIDATOR,
        CHECKBOX_REQUIRED_VALIDATOR,
        EMAIL_VALIDATOR,
        MIN_LENGTH_VALIDATOR,
        MAX_LENGTH_VALIDATOR,
        PATTERN_VALIDATOR;
export 'src/forms/errors.dart' show FormsErrorCode;
export 'src/forms/form_builder.dart' show FormBuilder, NonNullableFormBuilder, UntypedFormBuilder;
export 'src/forms/form_providers.dart'
    show FormsModule, ReactiveFormsModule, formsModuleWithConfig, reactiveFormsModuleWithConfig, ensureFormsInjectables;
export 'src/forms/model/model.dart'
    show
        AbstractControl,
        AbstractControlOptions,
        FormControl,
        FormControlOptions,
        FormControlState,
        FormControlStatus,
        FormHooks,
        FormGroup,
        FormRecord,
        FormArray,
        UntypedFormControl,
        UntypedFormGroup,
        UntypedFormArray,
        ControlEvent,
        ValueChangeEvent,
        StatusChangeEvent,
        TouchedChangeEvent,
        PristineChangeEvent,
        FormSubmittedEvent,
        FormResetEvent,
        isFormControl,
        isFormGroup,
        isFormRecord,
        isFormArray;
export 'src/forms/validators.dart' show Validators, NG_VALIDATORS, NG_ASYNC_VALIDATORS;
export 'src/forms/signals/signals.dart';
