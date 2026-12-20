// Port of angular/packages/core/test/acceptance/control_flow_for_spec.ts,
// control_flow_if_spec.ts and control_flow_switch_spec.ts.
import 'dart:collection';

import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/common/util/console.dart' show consoleSink;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'control_flow_test.ngx.dart';

@Pipe('multiply')
class Multiply implements PipeTransform {
  final ChangeDetectorRef changeDetectorRef = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int transform(int value, int by) => value * by;
}

// ----- @for -----

@Component(template: '@for (item of items(); track item; let idx = \$index) {{{item}}({{\$index}}/{{idx}})|}')
class ForItems {
  final items = signal([1, 2, 3]);
}

@Component(template: '@for (item of items(); track idx; let idx = \$index) {{{item}}({{idx}})|} @empty {Empty}')
class ForIndex {
  final items = signal<List<int>?>([1, 2, 3]);
}

@Component(template: '@for (item of items(); track \$index) {{{item}}|}')
class ForAny {
  final items = signal<Iterable<Object?>?>(null);
}

@Directive(selector: '[dir]', exportAs: 'dir')
class Reassigned implements DoCheck {
  List<int> data = [1];
  @override
  void ngDoCheck() => data = [2];
}

@Component(template: '<b dir #dir="dir"></b>@for (x of dir.data; track \$index) {{{ x }}}'
    '@for (x of [1, 2] ; track x) {{{ x | multiply: 2 }}}', imports: [Reassigned, Multiply])
class ForHook {}

final calls = <String>{};

@Component(template: '''
@if (true) {@if (true) {@for (item of items(); track trackItem(item, property)) {{{ item }}}}}
@for (item of items(); track \$index + offset) {{{ item }}}
@for (item of items(); track property.split('').indexWhere((c) => c == item) + \$index) {{{ item }}}''')
class ForTrack {
  final items = signal(['a', 'b', 'c']);
  final String property = 'hello';
  int offsetReads = 0;
  int get offset {
    offsetReads++;
    return 0;
  }

  Object trackItem(String item, String message) {
    calls.add('$item:$message');
    return item;
  }
}

class Item {
  Item(this.id, this.value);
  final int id;
  final int value;
}

@Component(template: '@for (item of items(); track item) {(<b>{{ item.value }}</b>)}')
class ForIdentity {
  final items = signal([Item(1, 0), Item(2, 1)]);
}

@Component(template: '@for (item of items(); track item) {({{ item.value }})}')
class ForCheap {
  final items = signal([Item(1, 0), Item(2, 1)]);
}

@Component(template: '@for (item of items(); track item.id) {(<b>{{ item.value }}</b>)}')
class ForId {
  final items = signal([Item(1, 0), Item(2, 1)]);
}

@Component(template: '@for (item of items(); track item) {{{ item }}}')
class ForStrings {
  final items = signal<Iterable<String>>(const []);
}

class ReactiveList extends ListBase<int> {
  final count = signal(2);
  @override
  int get length => count();
  @override
  set length(int value) => throw UnsupportedError('length');
  @override
  int operator [](int index) => index + 1;
  @override
  void operator []=(int index, int value) => throw UnsupportedError('[]=');
}

class ReactiveIterable extends Iterable<int> {
  final values = signal([1, 2]);
  @override
  Iterator<int> get iterator => values().iterator;
}

@Component(template: '@for (item of list; track item) {{{item}}|}-@for (item of iterable; track \$index) {{{item}}|}')
class ForReactive {
  final list = ReactiveList();
  final iterable = ReactiveIterable();
}

// ----- @if -----

@Component(template: '@if (show()) {Something} @else {Nothing}')
class IfElse {
  final show = signal(true);
}

@Component(template: '@if (value() | multiply: 2; as root) {<button (click)="log([value(), root])">{{ value() }}/{{ root }}</button>'
    '@if (value() | multiply: 3; as inner) {<button (click)="log([value(), root, inner])">{{ value() }}/{{ root }}/{{ inner }}</button>'
    '@if (value() | multiply: 4; as innermost) {<button (click)="log([value(), root, inner, innermost])">{{ value() }}/{{ root }}/{{ inner }}/{{ innermost }}</button>}}}',
    imports: [Multiply])
class IfNested {
  final value = signal(1);
  final logs = <List<int>>[];
  void log(List<int> value) => logs.add(value);
}

@Component(template: '''
@if (value() === 0; as alias) {zero {{ alias }}} @else if (value() | multiply: 2; as alias) {{{ value() }} {{ alias }}}|
@if ((value() | multiply: 2) === 2) {one} @else if ((value() | multiply: 2) === 4) {two} @else {nothing}''', imports: [Multiply])
class IfPipes {
  final value = signal(0);
}

// ----- @switch -----

@Component(template: '''
@switch (value()) {@case (0) {0} @case (1) {1} @default {default}}|
@switch (value() | multiply: 2) {@case (0) {0} @case (2) {2} @default {default}}|
@switch (value()) {@case (1 | multiply: 2) {2} @case (2 | multiply: 2) {4} @default {default}}|
@switch (value()) {@case (0) @case (1) {0 or 1} @case (2) {2} @default {default}}|
@switch (value()) {@case (0) {0} @default @case (1) {default or 1}}|
@switch (value()) {@case (0) {} @case (1) { <!-- empty --> } @case (2) {
} @case(3) @case (4) {3-4} @default {default}}|
''', imports: [Multiply])
class Switches {
  final value = signal(0);
}

// ----- projection into slots -----

@Component(selector: 'slot-cmp', template: 'Main: <ng-content/> Slot: <ng-content select="[foo]"/> Svg: <ng-content select="svg"/>')
class Slots {}

int directives = 0;

@Directive(selector: '[foo]')
class Foo {
  @Input('foo')
  Object? value;
  Foo() {
    directives++;
  }
}

@Directive(selector: '[templateDir]')
class TemplateDir implements OnInit {
  final ViewContainerRef container = inject<ViewContainerRef>(ViewContainerRef);
  final TemplateRef<Object?> template = inject<TemplateRef<Object?>>(TemplateRef);
  TemplateDir() {
    directives++;
  }
  @override
  void ngOnInit() => container.insert(container.createEmbeddedView(template, null));
}

@Component(template: r'''
<slot-cmp>Before @for (item of items(); track $index) {
  <b foo>{{ item }}</b>
} @empty {
  <b foo>Empty</b>
} After</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {<b foo>{{ item }}</b>} @empty {<b>Empty</b>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {<b foo>{{ item }}</b><i foo>{{ item }}</i>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {<b [foo]="item">{{ item }}</b>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {<ng-container foo><b>{{ item }}</b><i>,</i></ng-container>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {
  <!-- before -->
  <b foo>{{ item }}</b>
  <!-- after -->
}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {@for (item of items(); track $index) {<b foo>{{ item }}</b>}}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {<b *ngIf="true" foo>{{ item }}</b>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {<b *templateDir foo>{{ item }}</b>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {<ng-template templateDir foo>{{ item }}</ng-template>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {Hello <b foo>{{ item }}</b>}</slot-cmp>
<slot-cmp>@for (item of items(); track $index) {
  @let a = item + 1;
  @let b = a + 1;
  <b foo>{{ b }}</b>
}</slot-cmp>
''', imports: [Slots, Foo, TemplateDir, NgIf])
class ForSlots {
  final items = signal([1, 2]);
}

@Component(template: '''
<slot-cmp>@if (value()) {<b foo>if</b>} @else {<i>else</i>}</slot-cmp>
<slot-cmp>@if (value()) {<b>if</b>} @else {<i foo>else</i>}</slot-cmp>
<slot-cmp>@if (value()) {<svg><text>if</text></svg>} @else {<b foo>else</b>}</slot-cmp>
<slot-cmp>@if (value()) {<svg *ngIf="true"><text>if</text></svg>}</slot-cmp>
<slot-cmp>@if (value()) {@if (true) {<b foo>if</b>}}</slot-cmp>
<slot-cmp>@if (value()) {<b *templateDir foo>if</b>}</slot-cmp>
<slot-cmp>@switch (value()) {@case (true) {<b foo>if</b>} @default {<svg><text>else</text></svg>}}</slot-cmp>
''', imports: [Slots, TemplateDir, NgIf])
class IfSlots {
  final value = signal(true);
}

@Component(
    preserveWhitespaces: true,
    template: '<slot-cmp>@if (true) {<b foo>1</b>}</slot-cmp><slot-cmp>@if (true) { <b foo>1</b>}</slot-cmp>'
        '<slot-cmp>@for (i of [1]; track i) {<b foo>1</b>}</slot-cmp><slot-cmp>@for (i of [1]; track i) {<b foo>1</b>\n}</slot-cmp>',
    imports: [Slots])
class WhitespaceSlots {}

@Component(selector: 'toggled-slots', template: '@if (main()) {<ng-content/>}|@if (foo()) {<ng-content select="[foo]"/>}')
class ToggledSlots {
  final main = signal(true);
  final foo = signal(true);
}

@Component(selector: 're-slots', template: '<toggled-slots><ng-content/><ng-content select="[foo]" foo/></toggled-slots>', imports: [ToggledSlots])
class ReSlots {}

@Component(template: '''
<toggled-slots>@if (value()) {<b foo>if</b>} @else {<i>else</i>}</toggled-slots>
<re-slots>@if (value()) {<b foo>if</b>} @else {<i>else</i>}</re-slots>
<toggled-slots i18n>x @if (value()) {<b foo>if</b>} @else {<i>else</i>} y</toggled-slots>
''', imports: [ToggledSlots, ReSlots])
class ToggledBranches {
  final value = signal(true);
  @ViewChildren(ToggledSlots)
  late QueryList<ToggledSlots> slots;
}

@Directive(selector: '[failing]')
class Failing {
  @Input()
  set failing(bool value) => value ? throw StateError('failing') : null;
}

@Component(
    template: '<slot-cmp>@boundary {<b foo [failing]="fail()">ok</b>} @error {<b foo>error</b>}</slot-cmp>',
    imports: [Slots, Failing])
class BoundarySlots {
  final fail = signal(false);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture) {
    fixture.detectChanges();
    return textContentOf(fixture.nativeElement).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  group('@for', () {
    late List<String> warnings;
    final previous = consoleSink;
    setUp(() {
      warnings = [];
      consoleSink = (level, message) => level == 'warn' ? warnings.add(message) : null;
    });
    tearDown(() => consoleSink = previous);

    test('creates, removes and moves views', () {
      final byItem = create(ForItemsNgDef);
      final byIndex = create(ForIndexNgDef);
      for (final items in [
        [1, 2, 3],
        [1, 2],
        [1, 2, 3],
        [3, 2, 1],
        [1, 3],
        [1, 2, 3],
        [5, 2, 7],
        [1, 2, 3, 4, 5, 6],
        [5, 3, 7],
        <int>[],
      ]) {
        byItem.componentInstance.items.set(items);
        byIndex.componentInstance.items.set(items);
        expect(text(byItem), [for (final (i, item) in items.indexed) '$item($i/$i)|'].join());
        expect(text(byIndex), items.isEmpty ? 'Empty' : [for (final (i, item) in items.indexed) '$item($i)|'].join());
      }
      byIndex.componentInstance.items.set([0]);
      expect(text(byIndex), '0(0)|');
      byIndex.componentInstance.items.set(null);
      expect(text(byIndex), 'Empty');
    });

    test('iterates any iterable', () {
      final fixture = create(ForAnyNgDef);
      final items = fixture.componentInstance.items;
      expect(text(fixture), '');
      for (final (value, expected) in <(Iterable<Object?>?, String)>[
        ({'a', 'b'}, 'a|b|'),
        ({'a': 1, 'b': 2}.keys, 'a|b|'),
        (Iterable.generate(2), '0|1|'),
        ((() sync* {
          yield 'a';
          yield 'b';
        })(), 'a|b|'),
        (null, ''),
      ]) {
        items.set(value);
        expect(text(fixture), expected);
      }
    });

    test('sees the values set by hooks, and passes them through pipes', () {
      expect(text(create(ForHookNgDef)), '224');
    });

    test('tracks with the members of the component', () {
      calls.clear();
      final fixture = create(ForTrackNgDef);
      final c = fixture.componentInstance;
      expect(text(fixture), 'abcabcabc');
      expect(calls, {'a:hello', 'b:hello', 'c:hello'});
      final reads = c.offsetReads;
      expect(reads, isPositive);
      c.items.set(['b', 'c']);
      expect(text(fixture), 'bcbcbc');
      expect(c.offsetReads, greaterThan(reads));
    });

    test('warns about duplicated keys', () {
      for (final items in <Iterable<String>>[
        ['a', 'b', 'a', 'c', 'a'],
        {1: 'a', 2: 'b', 3: 'a', 4: 'c', 5: 'a'}.values,
      ]) {
        warnings.clear();
        final fixture = create(ForStringsNgDef);
        fixture.componentInstance.items.set(items);
        expect(text(fixture), 'abaca');
        expect(warnings, hasLength(1));
        expect(
            warnings.single,
            allOf(
                contains('NG0955: The provided track expression resulted in duplicated keys for a given collection.'),
                contains('Adjust the tracking expression such that it uniquely identifies all the items in the collection. '),
                contains('key "a" at index "0" and "2"'),
                contains('key "a" at index "2" and "4"')));
        warnings.clear();
        fixture.componentInstance.items.set(['x', 'y']);
        expect(text(fixture), 'xy');
        expect(warnings, isEmpty);
      }
    });

    test('warns about re-created collections of expensive views', () {
      final next = [Item(1, 1), Item(2, 2)];
      final identity = create(ForIdentityNgDef);
      final cheap = create(ForCheapNgDef);
      final byId = create(ForIdNgDef);
      expect([text(identity), text(cheap), text(byId)], everyElement('(0)(1)'));
      expect(warnings, isEmpty);
      cheap.componentInstance.items.set(next);
      byId.componentInstance.items.set(next);
      expect([text(cheap), text(byId)], everyElement('(1)(2)'));
      expect(warnings, isEmpty);
      identity.componentInstance.items.set(next);
      expect(text(identity), '(1)(2)');
      expect(warnings.single, contains('NG0956'));
    });

    test('reads the length and the iterator of the collection reactively', () {
      final fixture = create(ForReactiveNgDef);
      expect(textContentOf(fixture.nativeElement), '1|2|-1|2|');
      fixture.componentInstance
        ..list.count.set(4)
        ..iterable.values.set([1, 2, 3]);
      TestBed.tick();
      expect(textContentOf(fixture.nativeElement), '1|2|3|4|-1|2|3|');
    });
  });

  group('@if', () {
    test('adds and removes views', () {
      final fixture = create(IfElseNgDef);
      expect(text(fixture), 'Something');
      fixture.componentInstance.show.set(false);
      expect(text(fixture), 'Nothing');
    });

    test('exposes the aliases to nested blocks and listeners', () {
      final fixture = create(IfNestedNgDef);
      final c = fixture.componentInstance;
      for (final v in [1, 2]) {
        c.value.set(v);
        expect(text(fixture), '$v/${v * 2}$v/${v * 2}/${v * 3}$v/${v * 2}/${v * 3}/${v * 4}');
        c.logs.clear();
        for (final b in querySelectorAll(fixture.nativeElement, 'button')) {
          dispatchEvent(b, 'click');
        }
        expect(c.logs, [
          [v, v * 2],
          [v, v * 2, v * 3],
          [v, v * 2, v * 3, v * 4],
        ]);
      }
    });

    test('pipes and aliases in the conditions', () {
      final fixture = create(IfPipesNgDef);
      expect(text(fixture), 'zero true| nothing');
      fixture.componentInstance.value.set(2);
      expect(text(fixture), '2 4| two');
      fixture.componentInstance.value.set(1);
      expect(text(fixture), '1 2| one');
    });
  });

  test('@switch', () {
    final fixture = create(SwitchesNgDef);
    for (final (value, expected) in [
      (0, '0|0|default|0 or 1|0||'),
      (1, '1|2|default|0 or 1|default or 1||'),
      (2, 'default|default|2|2|default or 1||'),
      (4, 'default|default|4|default|default or 1|3-4|'),
      (5, 'default|default|default|default|default or 1|default|'),
    ]) {
      fixture.componentInstance.value.set(value);
      expect(text(fixture).replaceAll('| ', '|'), expected);
    }
  });

  group('projection', () {
    List<String> slots(ComponentFixture<Object?> fixture) {
      fixture.detectChanges();
      return [
        for (final e in querySelectorAll(fixture.nativeElement, 'slot-cmp'))
          textContentOf(e).replaceAll(RegExp('Main: | (Slot|Svg): '), '/').substring(1)
      ];
    }

    test('of @for', () {
      directives = 0;
      final fixture = create(ForSlotsNgDef);
      expect(slots(fixture), [
        'Before  After/12/',
        '/12/',
        '1122//',
        '/12/',
        '/1,2,/',
        '/12/',
        '1212//',
        '/12/',
        '/12/',
        '/12/',
        'Hello 1Hello 2//',
        '/34/',
      ]);
      expect(directives, 2 + 2 + 4 + 2 + 2 + 2 + 4 + 2 + 2 + 2 + 2 + 2 + 2 + 2);
      fixture.componentInstance.items.set([]);
      expect(slots(fixture), ['Before  After/Empty/', 'Empty//', for (var i = 0; i < 10; i++) '//']);
      fixture.componentInstance.items.set([1]);
      expect(slots(fixture).take(3), ['Before  After/1/', '/1/', '11//']);
    });

    test('of @if and @switch', () {
      final fixture = create(IfSlotsNgDef);
      for (final value in [true, false, true]) {
        fixture.componentInstance.value.set(value);
        expect(
            slots(fixture),
            value
                ? ['/if/', 'if//', '//if', '//if', 'if//', '/if/', '/if/']
                : ['else//', '/else/', '/else/', '//', '//', '//', '//else']);
      }
    });

    test('of branches into slots that come and go', () {
      final fixture = create(ToggledBranchesNgDef);
      final c = fixture.componentInstance;
      List<String> shown() {
        fixture.detectChanges();
        return [for (final e in querySelectorAll(fixture.nativeElement, 'toggled-slots')) textContentOf(e)];
      }

      // The second one is in <re-slots>, whose slots are not queried.
      expect(shown(), ['|if', '|if', 'x  y|if']);
      for (final (main, foo, value, expected) in [
        (true, false, true, ['|', 'x  y|']),
        (true, false, false, ['else|', 'x else y|']),
        (false, false, false, ['|', '|']),
        (false, true, false, ['|', '|']),
        (false, true, true, ['|if', '|if']),
        (true, true, true, ['|if', 'x  y|if']),
        (true, true, false, ['else|', 'x else y|']),
      ]) {
        c.value.set(value);
        for (final slots in c.slots) {
          slots
            ..main.set(main)
            ..foo.set(foo);
        }
        final [first, reProjected, last] = shown();
        expect([first, last], expected, reason: '$main $foo $value');
        expect(reProjected, value ? '|if' : 'else|');
      }
    });

    test('of @boundary', () {
      final fixture = create(BoundarySlotsNgDef);
      expect(slots(fixture), ['/ok/']);
      fixture.componentInstance.fail.set(true);
      expect(slots(fixture), ['error//']);
    });

    test('with whitespace', () {
      expect(slots(create(WhitespaceSlotsNgDef)), ['/1/', ' 1//', '/1/', '1\n//']);
    });
  });
}
