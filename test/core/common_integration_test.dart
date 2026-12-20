// Port of angular/packages/core/test/acceptance/common_integration_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'common_integration_test.ngx.dart';

@Directive(selector: '[dir]')
class Dir {}

@Component(selector: 'app-child', template: '<div dir>comp text</div>', changeDetection: ChangeDetectionStrategy.eager, imports: [Dir])
class Child {}

@Component(template: '''
<button (click)="toggle()"></button>
<ul><li *ngFor="let item of items(); index as i; count as n">{{ i }} of {{ n }}: {{ item }}</li></ul>
<app-child *ngFor="let item of items()"></app-child>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor, Child])
class Loop {
  final WritableSignal<List<String>> items = signal(['first', 'second']);
  void toggle() => items.set(items().isEmpty ? ['first', 'second'] : []);
}

class Row {
  Row(this.value, this.data);
  final String value;
  final List<String> data;
}

@Component(template: '''
<ul><li *ngFor="let row of items()"><span *ngFor="let cell of row.data" (click)="onClick(row.value, name())">{{
  cell }} - {{ row.value }} - {{ items().length }} - {{ name() }}</span></li></ul>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor])
class MultiLevel {
  final WritableSignal<String> name = signal('app');
  final WritableSignal<List<Row>> items = signal([
    Row('first', ['1', '2']),
    Row('second', ['3', '4'])
  ]);
  final List<String> events = [];
  void onClick(String value, String name) => events.addAll([value, name]);
}

class Level {
  Level(this.value, this.data);
  final String value;
  final List<Level> data;
}

@Component(template: '''
<div *ngFor="let i0 of items"><b *ngFor="let i1 of i0.data"><b *ngFor="let i2 of i1.data"><b *ngFor="let i3 of i2.data"
><b *ngFor="let i4 of i3.data"><b *ngFor="let i5 of i4.data"><b *ngFor="let i6 of i5.data"><b *ngFor="let i7 of i6.data"
><i *ngFor="let i8 of i7.data">{{ i8.value }}.{{ i7.value }}.{{ i6.value }}.{{ i5.value }}.{{ i4.value }}.{{ i3.value
}}.{{ i2.value }}.{{ i1.value }}.{{ i0.value }}.{{ value }}</i></b></b></b></b></b></b></b></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor])
class NineLevels {
  final String value = 'App';
  final List<Level> items = [_nest('abcdefgh', ['1', '2']), _nest('ABCDEFGH', ['3', '4'])];
}

Level _nest(String names, List<String> last) => Level(
    names[0], names.length == 1 ? [for (final v in last) Level(v, [])] : [_nest(names.substring(1), last)]);

@Component(template: '''
<div *ngIf="showing()">{{ one() }}</div>
<div *ngIf="showing()">{{ two() }}</div>
<p *ngIf="showing()"><b *ngIf="outer()"><i *ngIf="inner()">{{ one() }}</i></b></p>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf])
class Conditions {
  final WritableSignal<bool> showing = signal(true), outer = signal(true), inner = signal(true);
  final WritableSignal<String> one = signal('one'), two = signal('two');
}

@Component(template: '''
<ng-template #tpl>from tpl</ng-template>
<p><ng-template [ngTemplateOutlet]="showing() ? tpl : null"></ng-template></p>
<p><ng-container [ngTemplateOutlet]="showing() ? tpl : null"></ng-container></p>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgTemplateOutlet])
class Outlets {
  final WritableSignal<bool> showing = signal(false);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  Future<ComponentFixture<C>> create<C>(ComponentDef<C> def) async {
    final fixture = TestBed.createComponent(def);
    await fixture.whenStable();
    return fixture;
  }

  List<String> texts(Object root, String selector) =>
      [for (final e in querySelectorAll(root, selector)) (e as SElement).textContent];

  group('NgFor', () {
    test('updates a loop, its context and the directives in it', () async {
      final fixture = await create(LoopNgDef);
      final root = fixture.nativeElement;
      final c = fixture.componentInstance;
      expect(texts(root, 'li'), ['0 of 2: first', '1 of 2: second']);
      expect(querySelectorAll(root, '[dir]'), hasLength(2));
      c.items.set(['first', 'middle', 'second']);
      await fixture.whenStable();
      expect(texts(root, 'li'), ['0 of 3: first', '1 of 3: middle', '2 of 3: second']);
      expect(fixture.debugElement.queryAll(By.directive(Dir)), hasLength(3));
      expect(texts(root, 'app-child'), everyElement('comp text'));
      c.items.set(['first']);
      await fixture.whenStable();
      c.items()[0] = 'one';
      fixture.changeDetectorRef.markForCheck();
      await fixture.whenStable();
      expect(texts(root, 'li'), ['0 of 1: one']);
    });

    test('keeps the listeners of the parent view when its views are destroyed', () async {
      final fixture = await create(LoopNgDef);
      final button = querySelectorAll(fixture.nativeElement, 'button').single;
      for (final expected in [0, 2, 0]) {
        dispatchEvent(button, 'click');
        await fixture.whenStable();
        expect(texts(fixture.nativeElement, 'li'), hasLength(expected));
      }
    });

    test('in several levels, with listeners', () async {
      final fixture = await create(MultiLevelNgDef);
      final root = fixture.nativeElement;
      final c = fixture.componentInstance;
      expect(texts(root, 'span'),
          ['1 - first - 2 - app', '2 - first - 2 - app', '3 - second - 2 - app', '4 - second - 2 - app']);
      c.items.set([c.items().first]);
      c.name.set('other');
      await fixture.whenStable();
      expect(texts(root, 'span'), ['1 - first - 1 - other', '2 - first - 1 - other']);
      c.items.set([
        Row('first', ['one', '2']),
        Row('third', ['3'])
      ]);
      await fixture.whenStable();
      expect(texts(root, 'span'), ['one - first - 2 - other', '2 - first - 2 - other', '3 - third - 2 - other']);
      dispatchEvent(querySelectorAll(root, 'span').last, 'click');
      expect(c.events, ['third', 'other']);
    });

    test('reads the contexts of nine levels', () async {
      expect(texts((await create(NineLevelsNgDef)).nativeElement, 'i'),
          ['1.h.g.f.e.d.c.b.a.App', '2.h.g.f.e.d.c.b.a.App', '3.H.G.F.E.D.C.B.A.App', '4.H.G.F.E.D.C.B.A.App']);
    });
  });

  test('sibling and nested NgIf', () async {
    final fixture = await create(ConditionsNgDef);
    expect([texts(fixture.nativeElement, 'div'), texts(fixture.nativeElement, 'i')], [
      ['one', 'two'],
      ['one']
    ]);
    fixture.componentInstance
      ..one.set(r'$$one$$')
      ..two.set(r'$$two$$');
    await fixture.whenStable();
    expect([texts(fixture.nativeElement, 'div'), texts(fixture.nativeElement, 'i')], [
      [r'$$one$$', r'$$two$$'],
      [r'$$one$$']
    ]);
  });

  test('NgTemplateOutlet creates and removes its view', () async {
    final fixture = await create(OutletsNgDef);
    for (final showing in [false, true, false]) {
      fixture.componentInstance.showing.set(showing);
      await fixture.whenStable();
      expect(texts(fixture.nativeElement, 'p'), everyElement(showing ? 'from tpl' : ''));
    }
  });
}
