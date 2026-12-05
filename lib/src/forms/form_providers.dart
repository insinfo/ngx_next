// Port of angular/packages/forms/src/form_providers.ts.
//
// Angular's NgModules become constant lists of directive types, usable in a
// component's `imports` (like `CommonModule`); `withConfig` becomes a
// function returning the providers to add to the application (or a
// component).
import '../core/di/injector.dart';
import 'directives.dart';
import 'directives/radio_control_value_accessor.dart' show RadioControlRegistry, radioControlRegistryInjectable;
import 'directives/reactive_directives/form_control_directive.dart' show NG_MODEL_WITH_FORM_CONTROL_WARNING;
import 'directives/shared.dart' show CALL_SET_DISABLED_STATE, SetDisabledStateOption, setDisabledStateDefault;
import 'form_builder.dart';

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
  ensureFormsInjectables();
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
  ensureFormsInjectables();
  return <Provider>[
    ValueProvider(NG_MODEL_WITH_FORM_CONTROL_WARNING, warnOnNgModelWithFormControl ?? 'always'),
    ValueProvider(CALL_SET_DISABLED_STATE, callSetDisabledState ?? setDisabledStateDefault),
  ];
}

bool _registered = false;

/// Registers the `providedIn: 'root'` services of forms ([FormBuilder],
/// [NonNullableFormBuilder], [UntypedFormBuilder], [RadioControlRegistry]),
/// as Angular's `@Injectable({providedIn: 'root'})` metadata does.
/// Idempotent; called by [formsModuleWithConfig] and
/// [reactiveFormsModuleWithConfig].
// TODO(core): the ngx compiler registers `@Injectable` classes of
// applications; hand-written framework services need an equivalent (e.g.
// registration by the platform bootstrap), so that `inject(FormBuilder)`
// works without calling this first.
void ensureFormsInjectables() {
  if (_registered) return;
  _registered = true;
  injectableRegistry.putIfAbsent(FormBuilder, () => formBuilderInjectable);
  injectableRegistry.putIfAbsent(NonNullableFormBuilder, () => nonNullableFormBuilderInjectable);
  injectableRegistry.putIfAbsent(UntypedFormBuilder, () => untypedFormBuilderInjectable);
  injectableRegistry.putIfAbsent(RadioControlRegistry, () => radioControlRegistryInjectable);
}
