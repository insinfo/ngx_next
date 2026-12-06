import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

/// Group validator: `confirm` must equal `password`.
ValidationErrors? matchPasswords(AbstractControl<Object?> group) {
  final g = group as FormGroup;
  final password = g.get('password')?.value;
  final confirm = g.get('confirm')?.value;
  return password == confirm ? null : {'mismatch': true};
}

/// Reactive form: FormBuilder, validators, a group validator, a FormArray
/// with dynamic controls, reset, status.
@Component(
  selector: 'app-reactive-form',
  imports: [ReactiveFormsModule, JsonPipe],
  template: '''
<h2>Reactive</h2>
<form [formGroup]="signup" (ngSubmit)="submit()">
  <label>User <input id="rf-user" formControlName="username"></label>
  <label>Password <input id="rf-pass" type="password" formControlName="password"></label>
  <label>Confirm <input id="rf-confirm" type="password" formControlName="confirm"></label>
  @if (username.hasError('minlength')) {
    <p class="error" id="rf-user-error">User needs at least 3 characters.</p>
  }
  @if (signup.hasError('mismatch')) {
    <p class="error" id="rf-mismatch">Passwords do not match.</p>
  }
  <div formArrayName="tags" class="tags">
    @for (t of tags.controls; track t; let i = \$index) {
      <span class="tag"><input class="rf-tag" [formControlName]="i"><button type="button" class="rm-tag" (click)="tags.removeAt(i)">x</button></span>
    }
    <button type="button" id="rf-add-tag" (click)="addTag()">+ tag</button>
  </div>
  <button id="rf-submit" type="submit" [disabled]="signup.invalid">Sign up</button>
  <button id="rf-reset" type="button" (click)="reset()">Reset</button>
</form>
<p class="state" id="rf-state">status={{ signup.status }} pristine={{ signup.pristine }} submits={{ submits }}</p>
<pre id="rf-value">{{ signup.value | json }}</pre>
''',
  styles: ['.tags { display: flex; gap: 6px; align-items: center; margin: 6px 0; } .rf-tag { width: 80px; }'],
)
class ReactiveForm {
  final FormBuilder fb = inject<FormBuilder>(FormBuilder);
  late final FormGroup signup = fb.group({
    'username': ['', [Validators.required, Validators.minLength(3)]],
    'password': ['', Validators.required],
    'confirm': [''],
    'tags': fb.array(['dart']),
  }, const AbstractControlOptions(validators: matchPasswords));
  int submits = 0;

  AbstractControl<Object?> get username => signup.get('username')!;
  FormArray<AbstractControl<Object?>> get tags => signup.get('tags')! as FormArray<AbstractControl<Object?>>;

  void addTag() => tags.push(fb.control(''));

  void submit() => submits++;

  void reset() {
    signup.reset();
    submits = 0;
  }
}
