import 'package:ngx_next/animations.dart';
import 'package:ngx_next/core.dart';

/// `animate.enter` / `animate.leave` with CSS animations, and a legacy
/// `@angular/animations` trigger (provideAnimationsAsync).
@Component(
  selector: 'app-animations',
  styleUrl: 'animations_demo.scss',
  template: '''
<h2>Animations</h2>
<p>
  <button id="toggle" (click)="shown.set(!shown())">toggle</button>
  <button id="add-item" (click)="add()">add</button>
  <button id="remove-item" (click)="removeFirst()">remove</button>
  <button id="open" (click)="open.set(!open())">{{ open() ? 'close' : 'open' }}</button>
</p>
@if (shown()) {
  <div id="fading" class="box" animate.enter="fade-in" animate.leave="fade-out">I fade in and out</div>
}
<ul id="items">
  @for (item of items(); track item) {
    <li animate.enter="slide-in" animate.leave="fade-out">{{ item }}</li>
  }
</ul>
<div id="panel" [@openClose]="open() ? 'open' : 'closed'" (@openClose.done)="doneCount.set(doneCount() + 1)">panel</div>
<p class="muted" id="anim-done">transitions done: {{ doneCount() }}</p>
''',
  // Legacy animations (deprecated in Angular 22, still supported).
  animations: [
    trigger('openClose', [
      state('open', style({'height': '60px', 'background-color': '#fed7aa'})),
      state('closed', style({'height': '20px', 'background-color': '#ffedd5'})),
      transition('open <=> closed', [animate('200ms ease-in-out')]),
    ]),
  ],
)
class AnimationsDemo {
  final shown = signal(false);
  final open = signal(false);
  final items = signal(<String>['alpha', 'beta']);
  final doneCount = signal(0);
  int _next = 0;

  void add() => items.update((l) => [...l, 'item ${++_next}']);

  void removeFirst() => items.update((l) => l.isEmpty ? l : l.sublist(1));
}
