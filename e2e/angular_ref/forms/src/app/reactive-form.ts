import { JsonPipe } from '@angular/common';
import { Component, inject } from '@angular/core';
import { AbstractControl, FormArray, FormBuilder, ReactiveFormsModule, ValidationErrors, Validators } from '@angular/forms';

export function matchPasswords(group: AbstractControl): ValidationErrors | null {
  const password = group.get('password')?.value;
  const confirm = group.get('confirm')?.value;
  return password === confirm ? null : { mismatch: true };
}

@Component({
  selector: 'app-reactive-form',
  imports: [ReactiveFormsModule, JsonPipe],
  template: `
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
    @for (t of tags.controls; track t; let i = $index) {
      <span class="tag"><input class="rf-tag" [formControlName]="i"><button type="button" class="rm-tag" (click)="tags.removeAt(i)">x</button></span>
    }
    <button type="button" id="rf-add-tag" (click)="addTag()">+ tag</button>
  </div>
  <button id="rf-submit" type="submit" [disabled]="signup.invalid">Sign up</button>
  <button id="rf-reset" type="button" (click)="reset()">Reset</button>
</form>
<p class="state" id="rf-state">status={{ signup.status }} pristine={{ signup.pristine }} submits={{ submits }}</p>
<pre id="rf-value">{{ signup.value | json }}</pre>
`,
  styles: ['.tags { display: flex; gap: 6px; align-items: center; margin: 6px 0; } .rf-tag { width: 80px; }'],
})
export class ReactiveForm {
  private readonly fb = inject(FormBuilder);
  readonly signup = this.fb.group(
    {
      username: ['', [Validators.required, Validators.minLength(3)]],
      password: ['', Validators.required],
      confirm: [''],
      tags: this.fb.array(['dart']),
    },
    { validators: matchPasswords },
  );
  submits = 0;

  get username(): AbstractControl {
    return this.signup.get('username')!;
  }

  get tags(): FormArray {
    return this.signup.get('tags') as FormArray;
  }

  addTag() {
    this.tags.push(this.fb.control(''));
  }

  submit() {
    this.submits++;
  }

  reset() {
    this.signup.reset();
    this.submits = 0;
  }
}
