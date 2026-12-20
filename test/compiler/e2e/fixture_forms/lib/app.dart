// Forms compiled by the ngx builder: template-driven, reactive, custom
// value accessors and signal forms.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

import 'controls.dart';

/// Template-driven form (template_integration_spec).
@Component(
  selector: 'td-form',
  imports: [FormsModule, CounterInput, NestedInput, NoFoo, NoBar],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<form #f="ngForm" (ngSubmit)="onSubmit(f.value)">
  <div ngModelGroup="person" #person="ngModelGroup">
    <input id="first" name="first" [(ngModel)]="first" required minlength="2" #firstCtl="ngModel">
    <input id="last" name="last" ngModel>
  </div>
  <input id="agree" type="checkbox" name="agree" [(ngModel)]="agree">
  <select id="color" name="color" [(ngModel)]="color">
    <option value="red">Red</option>
    <option value="blue">Blue</option>
  </select>
  <input id="size-s" type="radio" name="size" value="s" [(ngModel)]="size">
  <input id="size-l" type="radio" name="size" value="l" [(ngModel)]="size">
  <input id="checked" name="checked" ngModel noFoo noBar>
  <counter-input id="counter" name="count" [(ngModel)]="count"></counter-input>
  <nested-input></nested-input>
  <span id="first-valid">{{ firstCtl.valid }}</span>
  <span id="form-valid">{{ f.valid }}</span>
  <span id="group-name">{{ person.name }}</span>
</form>
''',
)
class TdForm {
  String first = 'Nancy';
  bool agree = false;
  String color = 'red';
  String size = 's';
  int count = 3;
  Object? submitted;
  int submits = 0;

  @ViewChild('f')
  NgForm? form;

  void onSubmit(Object? value) {
    submitted = value;
    submits++;
  }
}

/// Reactive form (reactive_integration_spec), built with the root-provided
/// `FormBuilder`.
@Component(
  selector: 'reactive-form',
  imports: [ReactiveFormsModule, CounterInput],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<form [formGroup]="form" (ngSubmit)="submits = submits + 1">
  <input id="r-name" formControlName="name">
  <div formGroupName="address"><input id="r-city" formControlName="city"></div>
  <div formArrayName="tags">
    @for (c of tags.controls; track c; let i = \$index) {
      <input class="r-tag" [formControlName]="i">
    }
  </div>
  <counter-input id="r-counter" formControlName="count"></counter-input>
  <input id="r-standalone" [formControl]="standalone">
  <span id="r-valid">{{ form.valid }}</span>
</form>
''',
)
class ReactiveForm {
  final FormBuilder fb = inject<FormBuilder>(FormBuilder);
  final NonNullableFormBuilder nnfb = inject<NonNullableFormBuilder>(NonNullableFormBuilder);
  late final FormGroup form = fb.group({
    'name': ['Bess', Validators.required],
    'address': fb.group({'city': 'Paris'}),
    'tags': fb.array(['a', 'b']),
    'count': 7,
  });
  late final FormControl<String> standalone = nnfb.control<String>('solo');
  int submits = 0;

  FormArray<AbstractControl<Object?>> get tags => form.get('tags')! as FormArray<AbstractControl<Object?>>;
}

/// Signal forms (`[formField]`): native controls, a `FormValueControl`
/// custom control, a ControlValueAccessor and the interop rules.
@Component(
  selector: 'signal-form',
  imports: [FormField, RatingControl, NamedCva, StateProbe, PassThrough],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<input id="s-name" [formField]="f['name']">
<input id="s-age" type="number" [formField]="f['age']">
<rating-control id="s-rating" [formField]="f['rating']" stateProbe></rating-control>
<named-cva id="s-named" [formField]="f['name']" [name]="nameOverride()"></named-cva>
<named-cva id="s-named-default" [formField]="f['name']" name="fixed"></named-cva>
<div id="s-pass" passThrough [formField]="f['name']"></div>
''',
)
class SignalForm {
  final disableRating = signal(false);
  final nameOverride = signal('override');
  final model = signal<Map<String, Object?>>({'name': 'Ann', 'age': 30, 'rating': 2});
  late final FieldTree<Map<String, Object?>> f;

  SignalForm() {
    // In the constructor: `form()` needs the injection context.
    f = form(model, (p) {
      required(p['name']);
      disabled(p['rating'], when: (_) => disableRating());
    });
  }

  @ViewChild(RatingControl)
  RatingControl? rating;

  @ViewChild(StateProbe)
  StateProbe? probe;

  final named = viewChildren<NamedCva>(NamedCva);

  @ViewChild(PassThrough)
  PassThrough? pass;
}

@Component(
  selector: 'app-root',
  imports: [TdForm, ReactiveForm, SignalForm],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<td-form></td-form><reactive-form></reactive-form><signal-form></signal-form>',
)
class App {
  @ViewChild(TdForm)
  TdForm? td;

  @ViewChild(ReactiveForm)
  ReactiveForm? reactive;

  @ViewChild(SignalForm)
  SignalForm? signals;
}
