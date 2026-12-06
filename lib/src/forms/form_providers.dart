// Port of angular/packages/forms/src/form_providers.ts.
//
// Angular's NgModules become constant lists of directive types, usable in a
// component's `imports` (like `CommonModule`); `withConfig` becomes a
// function returning the providers to add to the application (or a
// component).
import '../core/di/injector.dart';
import 'directives.dart';
import 'directives/reactive_directives/form_control_directive.dart' show NG_MODEL_WITH_FORM_CONTROL_WARNING;
import 'directives/shared.dart' show CALL_SET_DISABLED_STATE, SetDisabledStateOption, setDisabledStateDefault;

/// Exports the required providers and directives for template-driven forms,
/// making them available for import by components (Angular's
/// `FormsModule`).
// ignore: constant_identifier_names
const List<Type> FormsModule = <Type>[...SHARED_FORM_DIRECTIVES, ...TEMPLATE_DRIVEN_DIRECTIVES];

/// Exports the required infrastructure and directives for reactive forms,
/// making them available for import by components (Angular's
/// `ReactiveFormsModule`).
// ignore: constant_identifier_names
const List<Type> ReactiveFormsModule = <Type>[...SHARED_FORM_DIRECTIVES, ...REACTIVE_DRIVEN_DIRECTIVES];

/// The providers of Angular's `FormsModule.withConfig(opts)`.
///
/// [callSetDisabledState] configures the default `setDisabledState`
/// behavior (default: [SetDisabledStateOption.always]).
List<Provider> formsModuleWithConfig({SetDisabledStateOption? callSetDisabledState}) {
  return <Provider>[
    ValueProvider(CALL_SET_DISABLED_STATE, callSetDisabledState ?? setDisabledStateDefault),
  ];
}

/// The providers of Angular's `ReactiveFormsModule.withConfig(opts)`.
///
/// [warnOnNgModelWithFormControl] configures when to emit a warning when
/// an `ngModel` binding is used with reactive form directives (`'always'`
/// (default), `'once'` or `'never'`). [callSetDisabledState] configures the
/// default `setDisabledState` behavior.
List<Provider> reactiveFormsModuleWithConfig(
    {String? warnOnNgModelWithFormControl, SetDisabledStateOption? callSetDisabledState}) {
  return <Provider>[
    ValueProvider(NG_MODEL_WITH_FORM_CONTROL_WARNING, warnOnNgModelWithFormControl ?? 'always'),
    ValueProvider(CALL_SET_DISABLED_STATE, callSetDisabledState ?? setDisabledStateDefault),
  ];
}
