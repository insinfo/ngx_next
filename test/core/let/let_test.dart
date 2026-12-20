// `@let` declarations read before their declaration by listeners and child
// views, and two-way bindings to template locals, after
// angular/packages/core/test/acceptance/let_spec.ts and authoring/model_inputs_spec.ts.
@TestOn('vm')
library;

import 'package:ngx_next/core.dart';
import 'package:ngx_next/common.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'let_test.ngx.dart';

@Directive(selector: '[counter]')
class Counter {
  final counter = model(0);
  void increment() => counter.update((v) => v + 1);
}

@Component(
  selector: 'let-listener',
  template: '<button (click)="log(value)">log</button>@let value = count() * 2;<b>{{ value }}</b>',
)
class LetListener {
  final count = signal(1);

  /// Hidden by the declaration of the template.
  int get value => -1;
  final logged = <int>[];
  void log(int v) => logged.add(v);
}

@Component(
  selector: 'let-child-view',
  imports: [NgIf],
  template: '@if (show()) {<i>{{ value }}</i>}<ng-template [ngIf]="show()"><u>{{ value }}</u></ng-template>'
      '<p>@let value = count() * 2;{{ value }}</p>',
)
class LetChildView {
  final show = signal(true);
  final count = signal(1);
  int get value => -1;
}

@Component(
  selector: 'two-way-locals',
  imports: [Counter],
  template: '@for (item of items; track item) {<b [(counter)]="item">{{ item() }}</b>}'
      '@let alias = items[0];<i [(counter)]="alias">{{ alias() }}</i>'
      '@if (items[1]; as second) {<u [(counter)]="second">{{ second() }}</u>}',
)
class TwoWayLocals {
  final items = [signal(1), signal(10)];
  final counters = viewChildren(Counter);
}

void main() {
  tearDown(TestBed.resetTestingModule);

  ComponentFixture<T> create<T>(ComponentDef<T> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture, String selector) =>
      textContentOf(querySelector(fixture.nativeElement, selector)!);

  test('a listener reads a @let declared after it', () {
    final fixture = create(LetListenerNgDef);
    final button = fixture.debugElement.query(By.css('button'))!;
    button.triggerEventHandler('click');
    fixture.componentInstance.count.set(4);
    fixture.detectChanges();
    button.triggerEventHandler('click');
    expect(fixture.componentInstance.logged, [2, 8]);
    expect(text(fixture, 'b'), '8');
  });

  test('child views read a @let declared after them', () {
    final fixture = create(LetChildViewNgDef);
    List<String> texts() => [for (final tag in ['i', 'u', 'p']) text(fixture, tag)];
    expect(texts(), ['2', '2', '2']);
    fixture.componentInstance.count.set(3);
    fixture.detectChanges();
    expect(texts(), ['6', '6', '6']);
  });

  test('two-way bindings write the signals held by template locals', () {
    final fixture = create(TwoWayLocalsNgDef);
    final page = fixture.componentInstance;
    final counters = page.counters();
    expect([for (final c in counters) c.counter()], [1, 10, 1, 10]);
    for (final c in counters) {
      c.increment();
    }
    expect([for (final s in page.items) s()], [2, 11]);
    fixture.detectChanges();
    expect([for (final c in counters) c.counter()], [2, 11, 2, 11]);
  });
}
