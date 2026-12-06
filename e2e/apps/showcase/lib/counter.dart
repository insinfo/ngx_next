import 'package:ngx_next/core.dart';

/// model() two-way binding, input() and output(), OnPush, host metadata.
@Component(
  selector: 'app-counter',
  changeDetection: ChangeDetectionStrategy.onPush,
  host: {
    'role': 'group',
    '[class.negative]': 'value() < 0',
    '[attr.data-value]': 'value()',
  },
  styles: [
    r'''
@use 'theme' as t;
:host { display: inline-flex; align-items: center; gap: 6px; padding: 4px 8px; border-radius: t.$radius; background: t.tint(t.$brand, 90%); }
:host(.negative) { background: t.tint(t.$accent, 85%); }
.value { min-width: 28px; text-align: center; font-weight: bold; }
small { color: t.$muted; }
'''
  ],
  template: '''
<button class="dec" (click)="add(-step())">-</button>
<span class="value">{{ value() }}</span>
<button class="inc" (click)="add(step())">+</button>
<small>step {{ step() }}</small>
''',
)
class Counter {
  final value = model<int>(0);
  final step = input<int>(1);
  final changed = output<int>();

  void add(int delta) {
    value.update((v) => v + delta);
    changed.emit(value());
  }
}

/// Parent of the counter: [(value)] two-way binding to a signal, an input
/// from a signal, an output handler and an effect.
@Component(
  selector: 'app-counter-panel',
  imports: [Counter],
  template: '''
<h2>Counter</h2>
<div class="row">
  <app-counter id="counter" [(value)]="count" [step]="step()" (changed)="onChanged(\$event)"></app-counter>
  <button id="step" (click)="step.set(step() === 1 ? 5 : 1)">step: {{ step() }}</button>
  <button id="reset" (click)="count.set(0)">reset</button>
</div>
<p class="info">count={{ count() }} doubled={{ doubled() }} parity={{ count() % 2 === 0 ? 'even' : 'odd' }}</p>
<ol class="log">
  @for (entry of log(); track \$index) {
    <li>{{ entry }}</li>
  }
</ol>
''',
  styles: ['.row { display: flex; gap: 8px; align-items: center; } .log { margin: 4px 0 0; color: #374151; }'],
)
class CounterPanel {
  final count = signal(0);
  final step = signal(1);
  late final doubled = computed(() => count() * 2);
  final log = signal(<String>[]);

  CounterPanel() {
    effect((_) {
      final c = count();
      untracked(() => log.update((l) => [...l.length >= 4 ? l.sublist(l.length - 3) : l, 'effect: count is $c']));
    });
  }

  void onChanged(int value) => log.update((l) => [...l.length >= 4 ? l.sublist(l.length - 3) : l, 'output: $value']);
}
