// Components of the `hostDirectives` cases of angular/packages/forms/signals/
// test/web/{form_field,focus}.spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

@Directive()
class StateDir {
  final state = model<String>('');
}

@Component(
  selector: 'state-control',
  template: '',
  hostDirectives: [
    HostDirective(StateDir, inputs: ['state: value'], outputs: ['stateChange: valueChange'])
  ],
)
class StateControl {}

@Directive()
class BaseControlDir {
  final value = model<String>('');
  final disabled = input<bool>(false);
}

@Directive(hostDirectives: [
  HostDirective(BaseControlDir, inputs: ['disabled', 'value'], outputs: ['valueChange'])
])
class IntermediaryDir {}

@Component(selector: 'transitive-control', template: '', hostDirectives: [IntermediaryDir])
class TransitiveControl {}

/// A control that applies `FormField` itself.
@Component(
  selector: 'composed-control',
  template: '{{ value() }}',
  hostDirectives: [
    HostDirective(FormField, inputs: ['formField'])
  ],
)
class ComposedControl with FormUiControl<String> implements FormValueControl<String> {
  @override
  final value = model<String>('');
  @override
  final InputSignalWithTransform<bool, Object?> disabled = input<bool>(false);
  @override
  final InputSignalWithTransform<bool, Object?> dirty = input<bool>(false);

  int focused = 0;
  @override
  void Function([FieldFocusOptions? options]) get focus => ([_]) => focused++;
}

@Component(
  selector: 'forms-app',
  imports: [FormField, StateControl, TransitiveControl],
  template: '<state-control [formField]="f"></state-control><transitive-control [formField]="f"></transitive-control>',
)
class FormsApp {
  FormsApp() {
    // Created in the injection context.
    f;
  }

  final isDisabled = signal(false);
  late final f = form<String>(signal('initial'), (p) => disabled(p, when: (_) => isDisabled()));
  final state = viewChild<StateDir>(StateDir);
  final base = viewChild<BaseControlDir>(BaseControlDir);
}

@Component(
    selector: 'composed-app',
    imports: [ComposedControl],
    template: '<composed-control [formField]="f"></composed-control>')
class ComposedApp {
  ComposedApp() {
    // Created in the injection context.
    f;
  }

  final isDisabled = signal(false);
  late final f = form<String>(signal('initial'), (p) => disabled(p, when: (_) => isDisabled()));
  final control = viewChild<ComposedControl>(ComposedControl);
}
