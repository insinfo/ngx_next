// Port of angular/packages/core/test/acceptance/listener_spec.ts (what
// listeners return is tested in host_listener/).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'listener_test.ngx.dart';

@Directive(selector: '[md-button]')
class MdButton {
  int counter = 0;
  @HostListener('click')
  void count() => counter++;
}

@Directive(selector: '[likes-clicks]')
class LikesClicks {
  int counter = 0;
  @HostListener('click')
  void count() => counter++;
}

@Directive(selector: '[throws-on-clicks]')
class ThrowsOnClicks {
  @HostListener('click')
  void dontCount() => throw StateError("I was clicked and I don't like it!");
}

@Component(
    selector: 'with-clicks',
    template: '<button likes-clicks (click)="count()" md-button>Click me!</button>',
    imports: [MdButton, LikesClicks])
class WithClicks {
  int counter = 0;
  void count() => counter++;
}

@Component(template: '<with-clicks></with-clicks><with-clicks></with-clicks>', imports: [WithClicks])
class TwoButtons {}

@Component(template: '<button throws-on-clicks likes-clicks></button>', imports: [ThrowsOnClicks, LikesClicks])
class OneThrows {}

@Directive(selector: '[foo]')
class FooDirective {
  @Input('foo')
  Object? model;
  @Output('fooChange')
  final EventEmitter<Object?> update = EventEmitter<Object?>();
}

@Component(template: '<div [(foo)]="someValue" (fooChange)="fooChange(\$event)"></div>', imports: [FooDirective])
class TwoWayAndOutput {
  int count = 0;
  Object? someValue = -1;
  @ViewChild(FooDirective)
  late FooDirective foo;
  void fooChange(Object? value) => count++;
}

final List<String> log = [];

@Directive(selector: '[dirA]')
class DirA {
  @HostListener('click')
  void count() => log.add('dirA');
}

@Directive(selector: '[dirB]')
class DirB {
  @HostListener('click')
  void count() => log.add('dirB');
}

@Component(template: '<button dirA dirB (click)="count()">Click me!</button>', imports: [DirA, DirB])
class Ordered {
  void count() => log.add('component');
}

@Component(template: '''
<button *ngIf="visible()" (click)="count()"></button>
<button *ngFor="let button of buttons()" (click)="count()"></button>
@if (section()) { @if (inner()) { <button (click)="count()"></button> } }
''', imports: [NgIf, NgFor])
class Removable {
  final WritableSignal<bool> visible = signal(true), section = signal(true), inner = signal(true);
  final WritableSignal<List<int>> buttons = signal([1, 2]);
  int counter = 0;
  void count() => counter++;
}

@Component(template: '')
class HostClicks {
  final List<String> events = [];
  @HostListener('click')
  void onClick() => events.add('click!');
}

/// Outputs named as DOM events, whose type accepts DOM events or not.
@Directive(selector: '[named]')
class NamedAsEvents {
  @Output()
  final EventEmitter<Object?> change = EventEmitter<Object?>();
  @Output()
  final EventEmitter<int> input = EventEmitter<int>();
  @Output()
  final EventEmitter<int> valueChange = EventEmitter<int>();
}

@Component(
    template: '<div named (change)="add(\$event)" (input)="add(\$event)" (valueChange)="events.add(0)"></div>',
    imports: [NamedAsEvents])
class ShadowedEvents {
  final List<Object?> events = [];
  @ViewChild(NamedAsEvents)
  late NamedAsEvents dir;
  void add(Object? event) => events.add(event);
}

class CountingErrorHandler extends ErrorHandler {
  int errors = 0;
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors++;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();

  test('every listener of an event on an element runs', () {
    final fixture = create(TwoButtonsNgDef);
    final buttons = fixture.debugElement.queryAll(By.css('button'));
    final components = fixture.debugElement.queryAll(By.css('with-clicks'));
    List<int> counters(int i) => [
          components[i].injector.get<WithClicks>(WithClicks).counter,
          buttons[i].injector.get<LikesClicks>(LikesClicks).counter,
          buttons[i].injector.get<MdButton>(MdButton).counter,
        ];
    dispatchEvent(buttons[0].nativeNode, 'click');
    expect([counters(0), counters(1)], [
      [1, 1, 1],
      [0, 0, 0]
    ]);
    dispatchEvent(buttons[1].nativeNode, 'click');
    expect([counters(0), counters(1)], [
      [1, 1, 1],
      [1, 1, 1]
    ]);
  });

  test('the others run when one throws', () {
    final handler = CountingErrorHandler();
    TestBed.configureTestingModule(rethrowApplicationErrors: false, providers: [ValueProvider(ErrorHandler, handler)]);
    final button = create(OneThrowsNgDef).debugElement.query(By.css('button'))!;
    dispatchEvent(button.nativeNode, 'click');
    expect([handler.errors, button.injector.get<LikesClicks>(LikesClicks).counter], [1, 1]);
  });

  test('an output listener runs once beside a two-way binding', () {
    final fixture = create(TwoWayAndOutputNgDef);
    final c = fixture.componentInstance;
    c.foo.update.emit(42);
    fixture.detectChanges();
    expect([c.count, c.someValue], [1, 42]);
  });

  test('listeners of directives run before those of the template', () {
    log.clear();
    dispatchEvent(querySelectorAll(create(OrderedNgDef).nativeElement, 'button').single, 'click');
    expect(log, ['dirA', 'dirB', 'component']);
  });

  test('listeners are removed with their view', () {
    final fixture = create(RemovableNgDef);
    final c = fixture.componentInstance;
    final buttons = querySelectorAll(fixture.nativeElement, 'button');
    void expectClicks(int expected) {
      fixture.detectChanges();
      c.counter = 0;
      for (final button in buttons) {
        dispatchEvent(button, 'click');
      }
      expect(c.counter, expected);
    }

    expectClicks(4);
    c.visible.set(false);
    expectClicks(3);
    c.buttons.set([]);
    expectClicks(1);
    c.inner.set(false);
    expectClicks(0);
    c.section.set(false);
    expectClicks(0);
  });

  test('a component listens to its host', () {
    final fixture = create(HostClicksNgDef);
    dispatchEvent(fixture.nativeElement, 'click');
    dispatchEvent(fixture.nativeElement, 'click');
    expect(fixture.componentInstance.events, ['click!', 'click!']);
  });

  test('DOM events named as an output run its listener when it accepts them', () {
    final fixture = create(ShadowedEventsNgDef);
    final c = fixture.componentInstance;
    final div = querySelectorAll(fixture.nativeElement, 'div').single;
    for (final name in ['change', 'input', 'valueChange']) {
      dispatchEvent(div, name);
    }
    expect(c.events, [isA<DomEvent>()]);
    c.events.clear();
    c.dir.change.emit('a');
    c.dir.input.emit(1);
    c.dir.valueChange.emit(2);
    expect(c.events, ['a', 1, 0]);
  });
}
