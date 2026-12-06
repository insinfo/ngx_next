import { Component } from '@angular/core';
import { ReactiveForm } from './reactive-form';
import { SignalForm } from './signal-form';
import { TemplateForm } from './template-form';

@Component({
  selector: 'app-root',
  imports: [TemplateForm, ReactiveForm, SignalForm],
  template: `
<h1>Forms</h1>
<section id="td"><app-template-form></app-template-form></section>
<section id="rf"><app-reactive-form></app-reactive-form></section>
<section id="sf"><app-signal-form></app-signal-form></section>
`,
})
export class App {}
