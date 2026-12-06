import { Component, signal } from '@angular/core';
import { Card, CardFooter } from './card';
import { CounterPanel } from './counter';
import { EncapsulationDemo } from './encapsulation';
import { Heavy } from './heavy';
import { PipesDemo } from './pipes-demo';
import { TodoList } from './todo-list';

@Component({
  selector: 'app-root',
  imports: [TodoList, CounterPanel, Card, CardFooter, EncapsulationDemo, PipesDemo, Heavy],
  template: `
<h1>ngx showcase</h1>
<section id="todos"><app-todo-list></app-todo-list></section>
<section id="counter-panel"><app-counter-panel></app-counter-panel></section>
<section id="cards">
  <h2>Projection</h2>
  <div class="cards">
    <app-card id="card-1">
      <span card-title>First card</span>
      <p>Body of the first card.</p>
      <app-card-footer>one</app-card-footer>
    </app-card>
    <app-card id="card-2">
      <span card-title>Second card</span>
      @if (expanded()) {
        <p class="more">More content, shown on demand.</p>
      }
      <button id="expand" (click)="expanded.update(toggle)">{{ expanded() ? 'less' : 'more' }}</button>
    </app-card>
  </div>
</section>
<section id="encapsulation"><app-encapsulation></app-encapsulation></section>
<section id="pipes"><app-pipes></app-pipes></section>
<section id="defer">
  <h2>Defer</h2>
  <button id="load-heavy" #trigger>Load heavy</button>
  @defer (on interaction(trigger)) {
    <app-heavy id="heavy"></app-heavy>
  } @placeholder {
    <p class="placeholder">Heavy component not loaded.</p>
  } @loading {
    <p class="loading">Loading...</p>
  }
</section>
`,
  styles: ['.cards { display: flex; gap: 12px; align-items: flex-start; }'],
})
export class App {
  readonly expanded = signal(false);

  toggle(v: boolean) {
    return !v;
  }
}
