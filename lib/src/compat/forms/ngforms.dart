// Ported from ngforms 5.0.0-dev.3 `lib/ngforms.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in this directory.
//
// The public API shared by `package:ngx_next/compat/ngforms/ngforms.dart`
// (ngforms) and `package:ngx_next/compat/ngx_forms/ngx_forms.dart` (the
// ngx_forms fork, same API).
import 'directives/radio_control_value_accessor.dart' show RadioControlRegistry;

export 'directives.dart'
    show
        composeValidators,
        setUpControl,
        setUpControlGroup,
        formDirectives,
        AbstractControlDirective,
        AbstractNgForm,
        ChangeFunction,
        CheckboxControlValueAccessor,
        ControlContainer,
        ControlValueAccessor,
        DefaultValueAccessor,
        Form,
        MaxLengthValidator,
        MemorizedForm,
        MinLengthValidator,
        NgControl,
        NgControlGroup,
        NgControlName,
        // ignore: deprecated_member_use_from_same_package
        NgControlStatus,
        NgForm,
        NgFormControl,
        NgFormModel,
        NgModel,
        NgSelectOption,
        ngValueAccessor,
        NumberValueAccessor,
        PatternValidator,
        RadioControlValueAccessor,
        RadioButtonState,
        RequiredValidator,
        SelectControlValueAccessor,
        TouchFunction,
        Validator,
        ValidatorFn;
export 'form_builder.dart' show FormBuilder;
export 'model.dart' show AbstractControl, ControlStatus, Control, AbstractControlGroup, ControlGroup, ControlArray;
export 'validators.dart' show ngValidators, Validators;

/// Shorthand set of providers used for building Angular forms.
///
/// ### Example
///
/// ```dart
/// runApp(MyAppNgFactory, [formProviders]);
/// ````
const List<Type> formProviders = [RadioControlRegistry];

/// See [formProviders] instead.
const List<Type> formBindings = formProviders;
