import { Component, ViewEncapsulation } from '@angular/core';

@Component({
  selector: 'app-emulated',
  styles: ['.box { background: #dcfce7; border: 2px solid #16a34a; padding: 4px; }'],
  template: '<div class="box">emulated <span class="global-none-marker">marker</span></div>',
})
export class Emulated {}

@Component({
  selector: 'app-none',
  encapsulation: ViewEncapsulation.None,
  styles: ['app-none .box { background: #fef9c3; border: 2px solid #ca8a04; padding: 4px; }'],
  template: '<div class="box">none</div>',
})
export class NoEncapsulation {}

@Component({
  selector: 'app-shadow',
  encapsulation: ViewEncapsulation.ShadowDom,
  styles: [':host { display: block; } .box { background: #fee2e2; border: 2px solid #dc2626; padding: 4px; }'],
  template: '<div class="box">shadow <slot></slot></div>',
})
export class Shadow {}

@Component({
  selector: 'app-encapsulation',
  imports: [Emulated, NoEncapsulation, Shadow],
  template: `
<h2>Encapsulation</h2>
<div class="row">
  <app-emulated></app-emulated>
  <app-none></app-none>
  <app-shadow><b>slotted</b></app-shadow>
  <div class="box">outside</div>
</div>
`,
  styles: ['.row { display: flex; gap: 8px; align-items: center; }'],
})
export class EncapsulationDemo {}
