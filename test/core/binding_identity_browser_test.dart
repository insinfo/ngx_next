// What dart2js makes of the code generated for the literals, the functions
// and the narrowed operands of bindings (see
// test/compiler/ngx/{binding_identity,expression_narrowing}_test.dart): in
// JavaScript the identity of closures and the null checks are compiled in
// another way than on the VM.
@TestOn('browser')
library;

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'binding_identity_browser_test.ngx.dart';

class Person {
  Person(this.name, {this.nick});
  final String name;
  final String? nick;
}

@Component(selector: 'identity-child', template: '', changeDetection: ChangeDetectionStrategy.eager)
class IdentityChild implements OnChanges {
  @Input()
  List<int> list = const [];
  @Input()
  Map<String, Object?> map = const {};
  @Input()
  int Function(int)? arrow;
  @Input()
  int Function(int)? method;
  final changes = <String>[];

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) => this.changes.add((changes.keys.toList()..sort()).join(' '));
}

class IdentityBase {
  int twice(int x) => x * 2;
}

@Component(
  selector: 'identity-parent',
  template: r"""<identity-child [list]="[...numbers, last]" [map]="{...extra, last: last}" [arrow]="(x) => x + last"
    [method]="twice"/>
<p>{{ person ? person.name : 'nobody' }}|{{ person && person.nick && upper(person.nick) }}|{{ person == null ? 0 : person.name.length }}</p>
@if (person && person.nick) {<b>{{ person.nick.length }}</b>}
<button (click)="person && greet(person)"></button>""",
  imports: [IdentityChild],
  changeDetection: ChangeDetectionStrategy.eager,
)
class IdentityParent extends IdentityBase {
  List<int> numbers = [1, 2];
  Map<String, Object?> extra = {'a': 1};
  int last = 3;
  Person? person = Person('ana', nick: 'an');
  final greeted = <String>[];
  String upper(String value) => value.toUpperCase();
  void greet(Person person) => greeted.add(person.name);

  @ViewChild(IdentityChild)
  IdentityChild? child;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  late ComponentFixture<IdentityParent> fixture;
  late IdentityParent parent;
  setUp(() {
    fixture = TestBed.createComponent(IdentityParentNgDef)..detectChanges();
    parent = fixture.componentInstance;
  });

  test('literals with spreads and functions keep their identity', () {
    final child = parent.child!;
    expect(child.changes, ['arrow list map method']);
    expect(child.list, [1, 2, 3]);
    expect(child.map, {'a': 1, 'last': 3});
    final (list, map, arrow, method) = (child.list, child.map, child.arrow!, child.method!);
    expect([arrow(1), method(4)], [4, 8]);

    fixture.detectChanges();
    expect(child.changes, hasLength(1));
    expect(identical(child.list, list) && identical(child.map, map), isTrue);
    expect(identical(child.arrow, arrow) && identical(child.method, method), isTrue);

    // The literals change with what they hold; the function reads it.
    parent.last = 10;
    fixture.detectChanges();
    expect(child.changes, ['arrow list map method', 'list map']);
    expect(child.list, [1, 2, 10]);
    expect(child.map, {'a': 1, 'last': 10});
    expect(identical(child.arrow, arrow), isTrue);
    expect(arrow(1), 11);
  });

  test('operands narrowed by the ones before them', () {
    final element = fixture.nativeElement as web.Element;
    String text(String selector) => element.querySelector(selector)?.textContent ?? 'none';
    void click() => (element.querySelector('button')! as web.HTMLElement).click();

    expect([text('p'), text('b')], ['ana|AN|3', '2']);
    click();
    parent.person = Person('bob');
    fixture.detectChanges();
    expect([text('p'), text('b')], ['bob||3', 'none']);
    click();
    parent.person = null;
    fixture.detectChanges();
    expect([text('p'), text('b')], ['nobody||0', 'none']);
    click();
    expect(parent.greeted, ['ana', 'bob']);
  });
}
