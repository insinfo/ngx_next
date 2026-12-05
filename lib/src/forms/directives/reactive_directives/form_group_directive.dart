// Port of angular/packages/forms/src/directives/reactive_directives/form_group_directive.ts.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../model/model.dart';
import '../../util/event_emitter.dart';
import '../control_container.dart';
import 'abstract_form_directive.dart';

const Provider formGroupDirectiveProvider = ExistingProvider(ControlContainer, FormGroupDirective);

/// Binds an existing `FormGroup` or `FormRecord` to a DOM element.
///
/// This directive accepts an existing `FormGroup` instance. It will then
/// use this `FormGroup` instance to match any child `FormControl`,
/// `FormGroup`/`FormRecord`, and `FormArray` instances to child
/// `FormControlName`, `FormGroupName`, and `FormArrayName` directives.
///
/// ```html
/// <form [formGroup]="form" (ngSubmit)="onSubmit()">
///   <input formControlName="first">
/// </form>
/// ```
@Directive(
  selector: '[formGroup]',
  providers: [formGroupDirectiveProvider],
  host: {'(submit)': 'onSubmit(\$event)', '(reset)': 'onReset()'},
  exportAs: 'ngForm',
)
class FormGroupDirective extends AbstractFormDirective {
  /// Must be created in the injection context of the host element.
  FormGroupDirective() : super();

  /// Creates the directive with explicit dependencies.
  FormGroupDirective.withValidators(super.validators, super.asyncValidators, [super.callSetDisabledState])
      : super.withValidators();

  /// Tracks the `FormGroup` bound to this directive.
  @Input('formGroup')
  @override
  FormGroup? form;

  /// Emits an event when the form submission has been triggered.
  @Output()
  @override
  final EventEmitter<Object?> ngSubmit = EventEmitter<Object?>();

  /// Returns the `FormGroup` bound to this directive.
  @override
  FormGroup get control => form!;
}
