import { ChangeDetectionStrategy, Component, computed, effect, input, model, output, signal, untracked } from '@angular/core';

@Component({
  selector: 'app-counter',
  changeDetection: ChangeDetectionStrategy.OnPush,
  host: {
    'role': 'group',
    '[class.negative]': 'value() < 0',
    '[attr.data-value]': 'value()',
  },
  styles: [
    `
@use 'theme' as t;
:host { display: inline-flex; align-items: center; gap: 6px; padding: 4px 8px; border-radius: t.$radius; background: t.tint(t.$brand, 90%); }
:host(.negative) { background: t.tint(t.$accent, 85%); }
.value { min-width: 28px; text-align: center; font-weight: bold; }
small { color: t.$muted; }
`,
  ],
  template: `
<button class="dec" (click)="add(-step())">-</button>
<span class="value">{{ value() }}</span>
<button class="inc" (click)="add(step())">+</button>
<small>step {{ step() }}</small>
`,
})
export class Counter {
  readonly value = model<number>(0);
  readonly step = input<number>(1);
  readonly changed = output<number>();

  add(delta: number) {
    this.value.update((v) => v + delta);
    this.changed.emit(this.value());
  }
}

@Component({
  selector: 'app-counter-panel',
  imports: [Counter],
  template: `
<h2>Counter</h2>
<div class="row">
  <app-counter id="counter" [(value)]="count" [step]="step()" (changed)="onChanged($event)"></app-counter>
  <button id="step" (click)="step.set(step() === 1 ? 5 : 1)">step: {{ step() }}</button>
  <button id="reset" (click)="count.set(0)">reset</button>
</div>
<p class="info">count={{ count() }} doubled={{ doubled() }} parity={{ count() % 2 === 0 ? 'even' : 'odd' }}</p>
<ol class="log">
  @for (entry of log(); track $index) {
    <li>{{ entry }}</li>
  }
</ol>
`,
  styles: ['.row { display: flex; gap: 8px; align-items: center; } .log { margin: 4px 0 0; color: #374151; }'],
})
export class CounterPanel {
  readonly count = signal(0);
  readonly step = signal(1);
  readonly doubled = computed(() => this.count() * 2);
  readonly log = signal<string[]>([]);

  constructor() {
    effect(() => {
      const c = this.count();
      untracked(() => this.log.update((l) => [...(l.length >= 4 ? l.slice(l.length - 3) : l), `effect: count is ${c}`]));
    });
  }

  onChanged(value: number) {
    this.log.update((l) => [...(l.length >= 4 ? l.slice(l.length - 3) : l), `output: ${value}`]);
  }
}
