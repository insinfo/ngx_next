// Port of angular/packages/core/test/acceptance/styling_spec.ts.
//
// Angular tells `undefined` (no value: the next source is used) from `null`
// (removes the style). Dart only has `null`, so a source gives way by having
// no key in its map.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'styling_test.ngx.dart';

typedef Styles = Map<String, Object?>;

// ----- one source -----

@Component(template: r'''
<div class="static" style="width: 1px" [class.dynamic]="true" [style.color]="'blue'" [style.height.px]="100"></div>
<div [class]="{dynamic: true}" [style]="{color: 'blue', width: '100px'}"></div>
<div class="static {{ 'dynamic' }}" style.color="blu{{ 'e' }}" style="width: {{ '100' }}px"></div>
<div style='content: "foo"'></div>
<div class="STATIC A B" [class]="{foo: true, A: false}" [class.bar]="true" [class.B]="false"></div>
<div style="width: 100px; height: 200px; color: red; background-color: yellow"
  [style]="{width: '110px', height: null}" [style.color]="'blue'" [style.height.px]="undefined"></div>
<div [ngClass]="['dynamic']" [ngStyle]="{'font-family': 'dynamic'}"></div>
<div [style.--my-var]="'100px'" [style.--MyVar]="'1px'"></div>
<div [style.color]></div><div [class.is-open]></div>
<div [style.color]="null" [style.--bg-color]="undefined" [style.margin]="''" [style.font-size]="'   '"></div>
<div [style.opacity]="0"></div>
<div [style.backgroundImage]="safe" [style]="{'clip-path': safe}"></div>
<div [class.px-3.5]="true"></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgClass, NgStyle])
class Basics {
  final Object safe = inject<DomSanitizer>(DomSanitizer).bypassSecurityTrustStyle('url("#test")');
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<div [class]="['a', null, 'c']" [class.extra]="true"></div>
<div [class]="['a', 0, false, '', 'hello there', {foo: true}, 'c']" [class.extra]="true"></div>
<div [class]="{a: true, 'hello there': true, c: true}" [class.extra]="true"></div>
''')
class ClassKeys {}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<p [style.width]="value"></p><p [style.margin-right]="value"></p>
<p [style]="'height: 25px !important; width: ' + value"></p><p [style]="'height: 25px; width: ' + value"></p>
<p [style.width.px]="number" [style.height.em]="number"></p>
''')
class Values {
  String value = '50px !important';
  Object? number = '200';
}

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '''
<p class="a{{ one }}b{{ two }}c"></p><p class="{{ one }}"></p><p class="zero i-{{ one }} {{ two }} three"></p>
<p style="content: &quot;a{{ one }}b{{ two }}&quot;"></p><p style="{{ self }}"></p>
<p style.font-family="f{{ one }}{{ two }}"></p><p style.width.px="{{ one }}{{ two }}7"></p>
''')
class Interpolated {
  Object? one = 1, two = 2;
  String self = 'content: "self"';
}

// ----- host bindings -----

@Directive(selector: '[host1]', host: {'class': 'HOST_1', 'style': 'font-family: c1'})
class Host1 {}

@Directive(selector: '[host2]', host: {'class': 'HOST_2', 'style': 'font-family: c2'})
class Host2 {}

@Directive(selector: '[subHost]', host: {'class': 'SUB', 'style': 'font-family: sub'})
class SubHost extends Host1 {}

@Component(template: '''
<div host2 host1 class="STATIC" style="color: blue"></div>
<div subHost class="STATIC" style="color: blue"></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Host1, Host2, SubHost])
class HostStatics {}

@Directive(selector: '[widthA]')
class WidthA {
  @Input('widthA')
  @HostBinding('style')
  Styles? styles;
}

@Directive(selector: '[widthB]', host: {'[style]': 'styles'})
class WidthB {
  @Input('widthB')
  Styles? styles;
}

@Component(template: '<div [style]="w0" [widthA]="w1" [widthB]="w2"></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [WidthB, WidthA])
class Order {
  Styles? w0, w1, w2;
}

@Directive(selector: '[withStyling]')
class WithStyling {
  @HostBinding('style.color')
  String color = 'red';
  @HostBinding('style.font-size')
  String fontSize = '100px';
  @HostBinding('class.dir')
  bool dirClass = true;
}

@Component(selector: 'styled-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '')
class StyledCmp {
  @HostBinding('style.width')
  String? width = '900px';
  @HostBinding('style.height')
  String height = '900px';
  @HostBinding('class.comp')
  bool compClass = true;
}

@Component(
    template: '<styled-cmp [style.opacity]="opacity" [style]="styles" [class.tpl]="tpl" withStyling></styled-cmp>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [WithStyling, StyledCmp])
class Combined {
  String? opacity = '0.5';
  Styles styles = {'width': 'auto'};
  bool tpl = true;
  @ViewChild(StyledCmp)
  late StyledCmp cmp;
  @ViewChild(WithStyling)
  late WithStyling dir;
}

@Directive(selector: '[superWidth]')
class SuperWidth {
  @HostBinding('style.width')
  String w1 = '100px';
}

@Directive(selector: '[subWidth]')
class SubWidth extends SuperWidth {
  @HostBinding('style.width')
  String w2 = '200px';
}

@Component(template: '<div subWidth [style]="styles"></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [SubWidth])
class Inherited {
  Styles styles = {'width': '300px'};
}

@Directive(selector: '[mapDir]', host: {'style': 'width: 0px; height: 0px', '[style]': 'map'})
class MapDir {
  Styles? map = {'width': '999px', 'height': '999px'};
}

@Component(
    template: '<div [style.width]="width" [style]="map" style="font-size: 99px" mapDir [class.xyz]="false"></div>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [MapDir])
class Collisions {
  String? width = '111px';
  Styles? map = {'width': '555px', 'opacity': '0.5'};
  @ViewChild(MapDir)
  late MapDir dir;
}

@Directive(selector: '[classDir]', host: {'class': 'own both', '[class]': 'map', '[class.prop]': 'prop'})
class ClassDir {
  Object? map;
  bool prop = false;
}

@Component(
    template: '<div class="tpl both" [class]="map" [class.prop]="prop" classDir></div><p classDir></p>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ClassDir])
class Classes {
  Object? map;
  bool prop = true;
  @ViewChildren(ClassDir)
  late QueryList<ClassDir> dirs;
}

@Component(template: '''
<div *ngFor="let item of items; let i = index" class="item item-{{ item }}" [style.height.px]="10 * i" mapDir></div>
<header class="header">header</header>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [NgFor, MapDir])
class Lists {
  List<int> items = [1, 2, 3];
}

// ----- class and style inputs -----

@Directive(selector: '[shadow]', host: {'class': 'DIRECTIVE', 'style': 'color: red'})
class Shadow {
  final List<Object?> values = [], styles = [];
  @Input('class')
  set klass(Object? value) => values.add(value);
  @Input('style')
  set style(Object? value) => styles.add(value);
}

@Component(template: '''
<div class="s1" [class]="value" style="width: 1px;" [style]="'height:1px;'" shadow></div>
<div class="s2 {{ value }}" shadow></div>
<div class="s3" shadow></div>
<div [class]="value" shadow></div>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Shadow])
class Shadows {
  Object? value = 'd1';
  @ViewChildren(Shadow)
  late QueryList<Shadow> dirs;
}

@Directive(selector: '[outputs]')
class WithOutputs {
  @Output('class')
  final classes = EventEmitter<String>();
  @Output('style')
  final styles = EventEmitter<String>();
}

@Component(
    template: '<div outputs class="s1" [class]="value" [style]="\'width: 10px\'" (class)="received.add(\$event)"></div>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [WithOutputs])
class Outputs {
  String value = 'd1';
  final received = <String>[];
  @ViewChild(WithOutputs)
  late WithOutputs dir;
}

@Directive(selector: '[suffix]')
class Suffix {
  @Input('class')
  String? klass;
  @HostBinding('class')
  String get hostClasses => '$klass SUFFIX';
}

@Component(template: '<div class="s1" suffix></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [Suffix])
class Circular {}

// ----- others -----

@Directive(selector: '[throwing]', host: {'[class.myDir]': 'myDir()'})
class Throwing {
  bool on = false;
  bool myDir() => on ? on : throw StateError('throw_myDir');
}

@Component(
    template: '<div [id]="check(id)"><span throwing [class]="check(klass)" [class.foo]="check(foo)"></span></div>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [Throwing])
class Recovering {
  Object id = 'throw_id', klass = 'throw_klass', foo = 'throw_foo';
  @ViewChild(Throwing, static: true)
  late Throwing dir;
  Object check(Object value) => value is String && value.startsWith('throw') ? throw StateError(value) : value;
}

@Directive(selector: '[capture]')
class Capture {
  final String html = outerHtmlOf(inject<ElementRef>(ElementRef).nativeElement);
}

@Component(template: '<div capture style="width: 200px" class="abc xyz"></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [Capture])
class Captured {
  @ViewChild(Capture)
  late Capture dir;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  List<SElement> all(ComponentFixture<Object?> fixture, String selector) =>
      querySelectorAll(fixture.nativeElement, selector).cast();
  List<String> classes(SElement e) => (e.getAttribute('class') ?? '').split(' ').where((c) => c.isNotEmpty).toList()..sort();
  String style(SElement e) =>
      ((e.getAttribute('style') ?? '').split(';').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()..sort())
          .join('; ');

  test('the bindings of a template', () {
    final fixture = create(BasicsNgDef);
    final divs = all(fixture, 'div');
    expect([for (final d in divs) classes(d).join(' ')],
        ['dynamic static', 'dynamic', 'dynamic static', '', 'STATIC bar foo', '', 'dynamic', '', '', '', '', '', '', 'px-3.5']);
    expect([for (final d in divs) style(d)], [
      'color: blue; height: 100px; width: 1px',
      'color: blue; width: 100px',
      'color: blue; width: 100px',
      'content: "foo"',
      '',
      'background-color: yellow; color: blue; width: 110px',
      'font-family: dynamic',
      '--MyVar: 1px; --my-var: 100px',
      '',
      '',
      '',
      'opacity: 0',
      'background-image: url("#test"); clip-path: url("#test")',
      '',
    ]);
    expect([for (final d in divs.sublist(8, 11)) d.hasAttribute('style') || d.hasAttribute('class')], [false, false, false]);
  });

  test('class keys which are not strings', () {
    final divs = all(create(ClassKeysNgDef), 'div');
    expect([for (final d in divs) classes(d).join(' ')], ['a c extra null', '0 a c extra false', 'a c extra']);
  });

  test('!important and units', () {
    final fixture = create(ValuesNgDef);
    final ps = all(fixture, 'p');
    expect([for (final p in ps) style(p)], [
      'width: 50px !important',
      'margin-right: 50px !important',
      'height: 25px !important; width: 50px !important',
      'height: 25px; width: 50px !important',
      'height: 200em; width: 200px',
    ]);
    fixture.componentInstance
      ..value = '50px!important'
      ..number = 0;
    fixture.detectChanges();
    expect([style(ps[0]), style(ps[4])], ['width: 50px !important', 'height: 0em; width: 0px']);
    fixture.componentInstance.number = null;
    fixture.detectChanges();
    expect(style(ps[4]), '');
  });

  test('interpolations', () {
    final fixture = create(InterpolatedNgDef);
    final ps = all(fixture, 'p');
    expect([for (final p in ps.take(3)) p.getAttribute('class')], ['a1b2c', '1', 'zero i-1 2 three']);
    expect([for (final p in ps.skip(3)) style(p)],
        ['content: "a1b2"', 'content: "self"', 'font-family: f12', 'width: 127px']);
    fixture.componentInstance
      ..one = ''
      ..two = null
      ..self = '';
    fixture.detectChanges();
    expect([for (final p in ps.take(3)) classes(p).join(' ')], ['abc', '', 'i- three zero']);
    expect([for (final p in ps.skip(3)) style(p)], ['content: "ab"', '', 'font-family: f', 'width: 7px']);
  });

  test('static classes and styles of hosts', () {
    final [several, inherited] = all(create(HostStaticsNgDef), 'div');
    expect([classes(several), style(several)], [
      ['HOST_1', 'HOST_2', 'STATIC'],
      'color: blue; font-family: c2'
    ]);
    expect([classes(inherited), style(inherited)], [
      ['HOST_1', 'STATIC', 'SUB'],
      'color: blue; font-family: sub'
    ]);
  });

  test('the template wins over the directives, and the last directive over the others', () {
    final fixture = create(OrderNgDef);
    final c = fixture.componentInstance;
    final [div] = all(fixture, 'div');
    for (final (w0, w1, w2, expected) in [
      ('100px', '200px', '300px', '100px'),
      (null, '200px', '300px', '200px'),
      (null, null, '300px', '300px'),
      (null, null, null, null),
      (null, null, '400px', '400px'),
      ('600px', '500px', '400px', '600px'),
      (null, '500px', '400px', '500px'),
    ]) {
      Styles? map(String? width) => width == null ? null : {'width': width};
      c
        ..w0 = map(w0)
        ..w1 = map(w1)
        ..w2 = map(w2);
      fixture.detectChanges();
      expect(style(div), expected == null ? '' : 'width: $expected', reason: '$w0 $w1 $w2');
    }
  });

  test('template, directive and component', () {
    final fixture = create(CombinedNgDef);
    final c = fixture.componentInstance;
    final [cmp] = all(fixture, 'styled-cmp');
    const rest = 'color: red; font-size: 100px; height: 900px';
    expect([style(cmp), classes(cmp)], [
      '$rest; opacity: 0.5; width: auto',
      ['comp', 'dir', 'tpl']
    ]);
    c
      ..styles = {}
      ..opacity = null
      ..tpl = false;
    fixture.detectChanges();
    expect([style(cmp), classes(cmp)], [
      '$rest; width: 900px',
      ['comp', 'dir']
    ]);
    c
      ..cmp.width = '800px'
      ..dir.fontSize = '100px';
    fixture.detectChanges();
    expect(style(cmp), '$rest; width: 800px');
    c
      ..styles = {'width': null}
      ..cmp.width = '700px';
    fixture.detectChanges();
    expect(style(cmp), rest);
    c
      ..styles = {}
      ..cmp.width = null;
    fixture.detectChanges();
    expect(style(cmp), rest);
  });

  test('superclass and subclass', () {
    final fixture = create(InheritedNgDef);
    final [div] = all(fixture, 'div');
    expect(style(div), 'width: 300px');
    fixture.componentInstance.styles = {'width': null};
    fixture.detectChanges();
    expect(style(div), '');
    fixture.componentInstance.styles = {};
    fixture.detectChanges();
    expect(style(div), 'width: 200px');
  });

  test('collisions of maps, properties and static styles', () {
    final fixture = create(CollisionsNgDef);
    final c = fixture.componentInstance;
    final [div] = all(fixture, 'div');
    void check(String expected) {
      fixture.detectChanges();
      expect(style(div), expected);
    }

    check('font-size: 99px; height: 999px; opacity: 0.5; width: 111px');
    c.map = {'height': '5px', 'font-size': '1px'};
    check('font-size: 1px; height: 5px; width: 111px');
    c.map = {};
    check('font-size: 99px; height: 999px; width: 111px');
    c.dir.map = null;
    check('font-size: 99px; height: 0px; width: 111px');
    c.dir.map = {'width': '1000px', 'height': '1100px', 'color': 'red', 'font-size': '3px'};
    check('color: red; font-size: 3px; height: 1100px; width: 111px');
    c.map = {'color': 'blue', 'opacity': '0.5'};
    check('color: blue; font-size: 3px; height: 1100px; opacity: 0.5; width: 111px');
    c.width = null;
    check('color: blue; font-size: 3px; height: 1100px; opacity: 0.5');
  });

  test('collisions of classes', () {
    final fixture = create(ClassesNgDef);
    final c = fixture.componentInstance;
    final [div] = all(fixture, 'div');
    final [p] = all(fixture, 'p');
    void check(List<String> expected, List<String> alone) {
      fixture.detectChanges();
      expect([classes(div), classes(p)], [expected, alone]);
    }

    check(['both', 'own', 'prop', 'tpl'], ['both', 'own']);
    c.map = {'own': false, 'a': true};
    for (final d in c.dirs) {
      d.map = 'own a b';
    }
    check(['a', 'b', 'both', 'prop', 'tpl'], ['a', 'b', 'both', 'own']);
    c
      ..map = {'a': false}
      ..prop = false;
    for (final d in c.dirs) {
      d
        ..map = ['a', 'both']
        ..prop = true;
    }
    check(['both', 'own', 'tpl'], ['a', 'both', 'own', 'prop']);
    c.map = null;
    for (final d in c.dirs) {
      d.map = null;
    }
    check(['both', 'own', 'tpl'], ['both', 'own', 'prop']);
  });

  test('elements of a list', () {
    final fixture = create(ListsNgDef);
    List<String> items() => [for (final d in all(fixture, 'div')) '${classes(d).join(' ')} ${style(d)}'];
    expect(items(), [
      'item item-1 height: 0px; width: 999px',
      'item item-2 height: 10px; width: 999px',
      'item item-3 height: 20px; width: 999px',
    ]);
    fixture.componentInstance.items = [2, 4];
    fixture.detectChanges();
    expect(items(), ['item item-2 height: 0px; width: 999px', 'item item-4 height: 10px; width: 999px']);
    expect(classes(all(fixture, 'header').single), ['header']);
  });

  test('class and style inputs get the static value too', () {
    final fixture = create(ShadowsNgDef);
    final c = fixture.componentInstance;
    final divs = all(fixture, 'div');
    final [first, second, third, fourth] = c.dirs.toList();
    expect([for (final d in c.dirs) d.values.last], ['s1 d1', 's2 d1', 's3', 'd1']);
    expect(first.styles.last, 'width: 1px; height:1px;');
    expect([for (final d in divs) classes(d)], [
      ['DIRECTIVE', 's1'],
      ['DIRECTIVE'],
      ['DIRECTIVE', 's3'],
      ['DIRECTIVE'],
    ]);
    expect(style(divs.first), 'color: red; width: 1px');
    c.value = null;
    fixture.detectChanges();
    expect([first.values.last, second.values.last, third.values.last, fourth.values.last], ['s1', 's2 ', 's3', null]);
    expect([third.values.length, fourth.values.length], [1, 2]);
  });

  test('outputs named class and style', () {
    final fixture = create(OutputsNgDef);
    final [div] = all(fixture, 'div');
    expect([classes(div), style(div)], [
      ['d1', 's1'],
      'width: 10px'
    ]);
    fixture.componentInstance
      ..dir.classes.emit('e1')
      ..value = 'd2';
    fixture.detectChanges();
    expect([fixture.componentInstance.received, classes(div)], [
      ['e1'],
      ['d2', 's1']
    ]);
  });

  test('a class input and a class host binding', () {
    expect(all(create(CircularNgDef), 'div').single.getAttribute('class'), 's1 SUFFIX');
  });

  test('recovers from errors', () {
    final fixture = TestBed.createComponent(RecoveringNgDef);
    final c = fixture.componentInstance;
    final [div] = all(fixture, 'div');
    final [span] = all(fixture, 'span');
    void check(String? error, String? id, List<String> expected) {
      if (error == null) {
        fixture.detectChanges();
      } else {
        expect(fixture.detectChanges, throwsA(predicate((e) => '$e'.contains(error))));
      }
      expect([div.getAttribute('id'), classes(span)], [id, expected]);
    }

    check('throw_id', null, []);
    c.id = 'myId';
    check('throw_klass', 'myId', []);
    c.klass = ['BAR'];
    check('throw_foo', 'myId', ['BAR']);
    c.foo = 'foo';
    check('throw_myDir', 'myId', ['BAR', 'foo']);
    c.dir.on = true;
    check(null, 'myId', ['BAR', 'foo', 'myDir']);
  });

  test('static values are set before the directives are created', () {
    final html = create(CapturedNgDef).componentInstance.dir.html;
    expect(html, allOf(contains('width: 200px'), contains('class="abc xyz"')));
  });
}
