// Port of angular/packages/core/test/acceptance/outputs_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'outputs_test.ngx.dart';

@Component(selector: 'button-toggle', template: '')
class ButtonToggle {
  @Output('change')
  final EventEmitter<void> change = EventEmitter<void>();
  @Output('reset')
  final EventEmitter<void> resetStream = EventEmitter<void>();
}

@Directive(selector: '[otherDir]')
class OtherDir {
  @Output('change')
  final EventEmitter<void> changeStream = EventEmitter<void>();
}

@Directive(selector: '[otherChangeDir]')
class OtherChangeDir {
  @Input()
  late bool change;
}

@Component(selector: 'destroy-comp', template: '')
class DestroyComp implements OnDestroy {
  final List<String> events = [];
  @override
  void ngOnDestroy() => events.add('destroy');
}

@Directive(selector: '[myButton]')
class MyButton {
  @Output()
  final EventEmitter<void> click = EventEmitter<void>();
}

abstract class Counts {
  int changes = 0, resets = 0, clicks = 0;
  void onChange() => changes++;
  void onReset() => resets++;
  void onClick() => clicks++;
}

@Component(
    template: '<button-toggle (change)="onChange(); counter = counter + 1" (reset)="onReset()"></button-toggle>',
    imports: [ButtonToggle])
class TwoOutputs extends Counts {
  int counter = 0;
  @ViewChild(ButtonToggle)
  late ButtonToggle toggle;
}

@Component(template: '''
<div *ngIf="outer">
  <button (click)="onClick()">Click me</button>
  <button-toggle *ngIf="inner" (change)="onChange()"></button-toggle>
  <destroy-comp></destroy-comp>
</div>
''', imports: [ButtonToggle, NgIf, DestroyComp])
class InNestedView extends Counts {
  bool outer = true, inner = true;
  @ViewChild(ButtonToggle)
  ButtonToggle? toggle;
  @ViewChild(DestroyComp)
  DestroyComp? destroyed;
}

@Component(template: '<button myButton (click)="onClick()">Click me</button>', imports: [MyButton])
class OutputAndEvent extends Counts {
  @ViewChild(MyButton)
  late MyButton dir;
}

@Component(
    template: '<button-toggle (change)="onChange()" otherDir otherChangeDir [change]="change"></button-toggle>',
    imports: [ButtonToggle, OtherDir, OtherChangeDir])
class SameName extends Counts {
  bool change = true;
  @ViewChild(ButtonToggle)
  late ButtonToggle toggle;
  @ViewChild(OtherDir)
  late OtherDir other;
  @ViewChild(OtherChangeDir)
  late OtherChangeDir input;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();

  test('run their listeners each time they emit', () {
    final c = create(TwoOutputsNgDef).componentInstance;
    c.toggle.change.emit(null);
    c.toggle.change.emit(null);
    c.toggle.resetStream.emit(null);
    expect([c.changes, c.counter, c.resets], [2, 2, 1]);
  });

  for (final name in ['inner', 'outer']) {
    test('are unsubscribed when the $name view is destroyed', () {
      final fixture = create(InNestedViewNgDef);
      final c = fixture.componentInstance;
      final toggle = c.toggle!, destroyed = c.destroyed!;
      final button = querySelectorAll(fixture.nativeElement, 'button').single;
      toggle.change.emit(null);
      dispatchEvent(button, 'click');
      expect([c.changes, c.clicks], [1, 1]);
      name == 'inner' ? c.inner = false : c.outer = false;
      fixture.detectChanges();
      expect(destroyed.events, name == 'inner' ? isEmpty : ['destroy']);
      toggle.change.emit(null);
      expect(toggle.change.hasListeners, isFalse);
      dispatchEvent(button, 'click');
      expect([c.changes, c.clicks], [1, name == 'inner' ? 2 : 1]);
    });
  }

  test('and DOM events of the same name both run the listener', () {
    final fixture = create(OutputAndEventNgDef);
    final c = fixture.componentInstance;
    dispatchEvent(querySelectorAll(fixture.nativeElement, 'button').single, 'click');
    expect(c.clicks, 1);
    c.dir.click.emit(null);
    expect(c.clicks, 2);
  });

  test('of several directives, and inputs, with the same name', () {
    final fixture = create(SameNameNgDef);
    final c = fixture.componentInstance;
    c.toggle.change.emit(null);
    c.other.changeStream.emit(null);
    expect([c.changes, c.input.change], [2, true]);
    c.change = false;
    fixture.detectChanges();
    expect(c.input.change, isFalse);
  });
}
