import { JsonPipe } from '@angular/common';
import { Component, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';

@Component({
  selector: 'app-template-form',
  imports: [FormsModule, JsonPipe],
  template: `
<h2>Template-driven</h2>
<form #tdf="ngForm" (ngSubmit)="submit(tdf.value)" novalidate>
  <label>Name <input id="td-name" name="name" [(ngModel)]="profile.name" required minlength="3" #name="ngModel"></label>
  <label>Email <input id="td-email" name="email" [(ngModel)]="profile.email" email #email="ngModel"></label>
  @if (name.invalid && name.touched) {
    <p class="error" id="td-name-error">
      @if (name.hasError('required')) { Name is required. }
      @if (name.hasError('minlength')) { Name needs at least 3 characters. }
    </p>
  }
  @if (email.hasError('email')) {
    <p class="error" id="td-email-error">Email is not valid.</p>
  }
  <div>
    <label><input id="td-news" type="checkbox" name="newsletter" [(ngModel)]="profile.newsletter"> Newsletter</label>
    <label>Plan
      <select id="td-plan" name="plan" [(ngModel)]="profile.plan">
        @for (p of plans; track p) {
          <option [value]="p">{{ p }}</option>
        }
      </select>
    </label>
    <label><input id="td-size-s" type="radio" name="size" value="s" [(ngModel)]="profile.size"> S</label>
    <label><input id="td-size-m" type="radio" name="size" value="m" [(ngModel)]="profile.size"> M</label>
  </div>
  <button id="td-submit" type="submit" [disabled]="tdf.invalid">Save</button>
</form>
<p class="state" id="td-state">valid={{ tdf.valid }} dirty={{ tdf.dirty }} touched={{ tdf.touched }} plan={{ profile.plan }}</p>
@if (submitted(); as s) {
  <pre id="td-result">{{ s | json }}</pre>
}
`,
})
export class TemplateForm {
  readonly profile = { name: '', email: '', newsletter: false, plan: 'free', size: 's' };
  readonly plans = ['free', 'pro', 'team'];
  readonly submitted = signal<unknown>(null);

  submit(value: unknown) {
    this.submitted.set(value);
  }
}
