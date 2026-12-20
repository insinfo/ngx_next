// Components of angular/packages/forms/signals/test/web/dynamic_binding.spec.ts
// and of the "field bindings" cases of form_field.spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

@Component(selector: 'custom-input', template: '')
class CustomInput with FormUiControl<String> implements FormValueControl<String> {
  @override
  final value = model.required<String>();
  @override
  final InputSignalWithTransform<bool, Object?> disabled = input<bool>(false);
}

@Component(selector: 'custom-checkbox', template: '')
class CustomCheckbox with FormUiControl<bool> implements FormCheckboxControl {
  @override
  final checked = model.required<bool>();
  @override
  final InputSignalWithTransform<bool, Object?> required = input<bool>(false);
}

/// Has its own `formField` input: not a control.
@Component(selector: 'complex-control', template: '')
class ComplexControl {
  final formField = input.required<FieldTree<String>>();
  final value = model<String>('');
}

@Component(selector: 'invalid-field-host', template: '')
class InvalidFieldHost {}

/// Exposes its model under the name `value`.
@Directive()
class StateDir {
  final state = model<String>('');
}

@Component(selector: 'state-control', template: '', hostDirectives: [
  HostDirective(StateDir, inputs: ['state: value'], outputs: ['stateChange: valueChange'])
])
class StateControl {
  final StateDir dir = inject(StateDir);
}

/// Applies `FormField` itself, bound with the bindings of the component.
@Component(selector: 'string-control', template: '', hostDirectives: [
  HostDirective(FormField, inputs: ['formField'])
])
class StringControl with FormUiControl<String> implements FormValueControl<String> {
  final FormField fieldDirective = inject(FormField);
  @override
  final value = model<String>('');
}

/// No control directive: `formField` is an input like any other.
@Component(selector: 'plain-input', template: '{{ formField }}')
class PlainInput {
  @Input()
  String formField = '';
}
