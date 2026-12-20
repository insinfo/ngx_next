// Port of angular/packages/core/test/acceptance/{expressions,embedded_views}_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'expressions_test.ngx.dart';

class Holder {
  String field = 'value';
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: r'{{ method(prop?.field) == null }}-{{ method($safeNavigationMigration(prop?.field)) }}')
class SafeCalls {
  Holder? prop;
  String? method(String? param) => param;
}

class Counted {
  int count = 5;
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<button id="b0" (click)="a++"></button>
<button id="b1" (click)="++b"></button>
<button id="b2" (click)="c--"></button>
<button id="b3" (click)="--d"></button>
<button id="b4" (click)="obj.count++"></button>
<button id="b5" (click)="--obj.count"></button>
<button id="b6" (click)="items[0]++"></button>
<button id="b7" (click)="--items[index]"></button>
<button id="b8" (click)="captured = capture(a++)"></button>
<button id="b9" (click)="captured = capture(++a)"></button>
<button id="b10" (click)="execute(() => a++)"></button>
<div>{{ a }}-{{ b }}-{{ c }}-{{ d }} {{ obj.count }}-{{ items[0] }}-{{ items[1] }} {{ captured }}</div>
''')
class Updates {
  int a = 0, b = 0, c = 10, d = 10, captured = 0;
  final Counted obj = Counted();
  final List<int> items = [10, 20];
  final int index = 1;
  int capture(int value) => value;
  void execute(void Function() fn) => fn();
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<button id="b0" (click)="result = a+++b"></button>
<button id="b1" (click)="result = a- --b"></button>
<button id="b2" (click)="result = a+++ +b"></button>
<button id="b3" (click)="result = -a++"></button>
<button id="b4" (click)="result = a++ ** 2"></button>
<button id="b5" (click)="result = 2 ** b++"></button>
<button id="b6" (click)="result = a++ + ++a"></button>
<button id="b7" (click)="result = a++ - a--"></button>
''')
class Precedence {
  int a = 5, b = 3;
  num result = 0;
}

@Component(selector: 'child-cmp', changeDetection: ChangeDetectionStrategy.eager, template: 'Child')
class ChildCmp {
  @Input()
  void Function()? addItemFn;
}

@Component(template: '<child-cmp *ngIf="true" [addItemFn]="addItem"></child-cmp>', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf, ChildCmp])
class ImplicitReceiver {
  final List<String> added = [];
  final String item = 'CmpItem';
  void addItem() => added.add(item);
  @ViewChild(ChildCmp)
  late ChildCmp child;
}

@Component(template: '''
<ng-template let-a [ngIf]="true">{{ a }}</ng-template><ng-template [ngIf]="true">
<ng-template [ngIf]="true">{{ this.myProp }}{{ myProp }}</ng-template></ng-template>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgIf])
class ImplicitReads {
  final String myProp = 'Hello';
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture, [String? selector]) =>
      ((selector == null ? fixture.nativeElement : querySelectorAll(fixture.nativeElement, selector).single) as SElement)
          .textContent
          .trim();
  void click(ComponentFixture<Object?> fixture, int button) {
    dispatchEvent(querySelectorAll(fixture.nativeElement, '#b$button').single, 'click');
    fixture.detectChanges();
  }

  test(r'safe calls give null, with and without $safeNavigationMigration', () {
    final fixture = create(SafeCallsNgDef);
    expect(text(fixture), 'true-');
    fixture.componentInstance.prop = Holder();
    fixture.detectChanges();
    expect(text(fixture), 'false-value');
  });

  group('++ and --', () {
    test('update members, properties and items', () {
      final fixture = create(UpdatesNgDef);
      void after(List<int> buttons, String expected) {
        for (final b in buttons) {
          click(fixture, b);
        }
        expect(text(fixture, 'div'), expected, reason: '$buttons');
      }

      after([], '0-0-10-10 5-10-20 0');
      after([0, 1, 2, 3], '1-1-9-9 5-10-20 0');
      after([4, 6], '1-1-9-9 6-11-20 0');
      after([5, 7], '1-1-9-9 5-11-19 0');
      // The value before the update for a postfix, after it for a prefix.
      after([8], '2-1-9-9 5-11-19 1');
      after([9], '3-1-9-9 5-11-19 3');
      after([10], '4-1-9-9 5-11-19 3');
    });

    test('have the precedence and the order of JavaScript', () {
      const expected = [(8, 6, 3), (3, 5, 2), (8, 6, 3), (-5, 6, 3), (25, 6, 3), (8, 5, 4), (12, 7, 3), (-1, 5, 3)];
      for (final (button, result) in expected.indexed) {
        final fixture = create(PrecedenceNgDef);
        click(fixture, button);
        final c = fixture.componentInstance;
        expect((c.result, c.a, c.b), result, reason: 'button $button');
      }
    });
  });

  group('embedded views', () {
    test('tear members of the component off with their receiver', () {
      final c = create(ImplicitReceiverNgDef).componentInstance;
      c.child.addItemFn!();
      c.child.addItemFn!();
      expect(c.added, ['CmpItem', 'CmpItem']);
    });

    test('read template variables and, through this too, members', () {
      expect(text(create(ImplicitReadsNgDef)).replaceAll(RegExp(r'\s'), ''), 'trueHelloHello');
    });
  });
}
