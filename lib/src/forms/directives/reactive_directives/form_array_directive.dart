// Port of angular/packages/forms/src/directives/reactive_directives/form_array_directive.ts.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../model/model.dart';
import '../../util/event_emitter.dart';
import '../control_container.dart';
import 'abstract_form_directive.dart';

const Provider formArrayDirectiveProvider = ExistingProvider(ControlContainer, FormArrayDirective);

/// Binds an existing `FormArray` to a DOM element.
///
/// This directive is designed to be used with a standalone `FormArray`
/// (i.e. not part of a `FormGroup`).
///
/// ```html
/// <form [formArray]="form" (ngSubmit)="onSubmit()">
///   @for (control of form.controls; track $index) {
///     <input [formControlName]="$index">
///   }
/// </form>
/// ```
@Directive(
  selector: '[formArray]',
  providers: [formArrayDirectiveProvider],
  host: {'(submit)': 'onSubmit(\$event)', '(reset)': 'onReset()'},
  exportAs: 'ngForm',
)
class FormArrayDirective extends AbstractFormDirective {
  /// Must be created in the injection context of the host element.
  FormArrayDirective() : super();

  /// Creates the directive with explicit dependencies.
  FormArrayDirective.withValidators(super.validators, super.asyncValidators, [super.callSetDisabledState])
      : super.withValidators();

  /// Tracks the `FormArray` bound to this directive.
  @Input('formArray')
  @override
  FormArray<AbstractControl<Object?>>? form;

  /// Emits an event when the form submission has been triggered.
  @Output()
  @override
  final EventEmitter<Object?> ngSubmit = EventEmitter<Object?>();

  /// Returns the `FormArray` bound to this directive.
  @override
  FormArray<AbstractControl<Object?>> get control => form!;
}
