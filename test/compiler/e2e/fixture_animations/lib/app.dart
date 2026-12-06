import 'package:ngx_next/animations.dart';
import 'package:ngx_next/core.dart';

/// A component animating its host with host bindings.
@Component(
  selector: 'host-anim',
  template: 'host {{ label }}',
  host: {'animate.enter': 'host-in', '(animate.leave)': 'onLeave(\$event)'},
)
class HostAnim {
  @Input()
  String label = '';

  static final List<String> log = [];
  static final List<AnimationCallbackEvent> pending = [];

  void onLeave(AnimationCallbackEvent event) {
    log.add('host leave $label');
    pending.add(event);
  }
}

/// `animate.enter` / `animate.leave` (native animations).
@Component(
  selector: 'native-cmp',
  imports: [HostAnim],
  template: '''
@if (show()) {
  <div id="cls" animate.enter="fade-in" animate.leave="fade-out">classes</div>
}
@if (showBound()) {
  <p id="bound" [animate.enter]="enterClass()" [animate.leave]="['slide-out', 'fast']">bound</p>
}
@if (showFn()) {
  <span id="fn" (animate.enter)="entered(\$event)" (animate.leave)="leaving(\$event)">fn</span>
}
<ul>
  @for (item of items(); track item) {
    <li animate.leave="item-out">{{ item }}</li>
  }
</ul>
@if (showHost()) {
  <host-anim label="h"></host-anim>
}
''',
)
class NativeCmp {
  final show = signal(true);
  final showBound = signal(true);
  final showFn = signal(true);
  final showHost = signal(true);
  final items = signal(<String>['a', 'b', 'c']);
  final enterClass = signal('slide-in');

  final List<String> log = [];
  final List<AnimationCallbackEvent> pendingLeaves = [];

  void entered(AnimationCallbackEvent event) => log.add('entered ${event.target.runtimeType}');

  void leaving(AnimationCallbackEvent event) {
    log.add('leaving');
    pendingLeaves.add(event);
  }
}

/// Legacy `@angular/animations` triggers.
@Component(
  selector: 'legacy-cmp',
  template: '''
<div id="panel" [@openClose]="isOpen() ? 'open' : 'closed'"
     (@openClose.start)="onEvent(\$event)" (@openClose.done)="onEvent(\$event)">panel</div>
@if (show()) {
  <p id="fade" @fade (@fade.done)="onEvent(\$event)">fading</p>
}
<section [@.disabled]="disabled()"><b [@openClose]="isOpen() ? 'open' : 'closed'">inner</b></section>
''',
  animations: [
    trigger('openClose', [
      state('open', style({'height': '100px'})),
      state('closed', style({'height': '0px'})),
      transition('open <=> closed', [animate(100)]),
    ]),
    trigger('fade', [
      transition(':enter', [style({'opacity': 0}), animate(50, style({'opacity': 1}))]),
      transition(':leave', [animate(50, style({'opacity': 0}))]),
    ]),
    // Host bindings use the component's renderer, hence its triggers.
    trigger('hostTrigger', [transition('* => *', [animate(10)])]),
  ],
  host: {'[@hostTrigger]': 'hostState()'},
)
class LegacyCmp {
  final isOpen = signal(true);
  final show = signal(true);
  final disabled = signal(true);
  final hostState = signal('a');
  final List<String> log = [];

  void onEvent(AnimationEvent e) => log.add('${e.triggerName}.${e.phaseName} ${e.fromState}->${e.toState}');
}

@Component(
  selector: 'app-root',
  imports: [NativeCmp, LegacyCmp],
  template: '<native-cmp></native-cmp><legacy-cmp></legacy-cmp>',
)
class App {}
