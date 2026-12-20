// Port of angular/packages/core/test/acceptance/property_binding_spec.ts,
// property_interpolation_spec.ts and listener_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'bindings_test.ngx.dart';

@Component(selector: 'for-cmp', template: '')
class ForCmp {
  @Input('for')
  String? forId;
  @Input()
  String? ariaLabel;
  @Input('aria-hidden')
  String? hiddenLabel;
}

@Directive(selector: '[field]')
class Field {
  @Input()
  String? field = 'Default';
}

@Directive(selector: 'img[srcHost]', host: {'[src]': 'cmp.source()'})
class SrcHost {
  final Properties cmp = inject<Properties>(Properties);
}

@Component(template: r'''
<span [id]="text()"></span>
<img [src]="source()"><video [src]="source()"></video><img srcHost><video [attr.src]="source()"></video>
<label [for]="value()"></label>
<for-cmp [for]="value()" [ariaLabel]="value()" [aria-hidden]="value()"></for-cmp>
<button [ariaLabel]="value()" [ariaHasPopup]="value()"></button>
<button aria-label="{{ value() }} menu"></button>
<button [aria-label]="value()"></button>
<a [href]="url()"></a>
<input [required]="flag()"><input [required]="!flag()">
<i id="{{ '_' + value() + '_' }}"></i>
<i [id]="'{{ id }}'"></i><i [id]="'{{ \' }}'"></i>
<b [field]="text()"></b>
''', imports: [ForCmp, Field, SrcHost])
class Properties {
  final source = signal<Object?>(null);
  final text = signal<String?>(null);
  final value = signal('a');
  final url = signal<Object>('javascript:alert("x")');
  final flag = signal(false);
  @ViewChild(ForCmp, static: true)
  late ForCmp cmp;
  @ViewChild(Field, static: true)
  late Field field;
}

@Directive(selector: '[myButton]')
class MyButton {
  @Input()
  bool? disabled;
}

@Directive(selector: '[otherDisabled]')
class OtherDisabled {
  @Input()
  bool? disabled;
}

@Directive(selector: '[otherDir]')
class OtherDir {
  @Input()
  int? id;
  @Output('click')
  final clicks = EventEmitter<int>();
}

@Directive(selector: '[idDir]')
class IdDir {
  @Input('id')
  String? text;
}

@Component(template: '''
<button myButton otherDisabled otherDir [id]="id()" [disabled]="disabled()" (click)="counter = counter + 1">1</button>
<button myButton [id]="id()" [disabled]="disabled()">2</button>
<button idDir [id]="text()">3</button>
@if (disabled()) {<button [id]="text()">4</button>} @else {<button otherDir [id]="id()">5</button>}
''', imports: [MyButton, OtherDisabled, OtherDir, IdDir])
class Inputs {
  final id = signal(0);
  final disabled = signal(true);
  final text = signal('one');
  int counter = 0;
  @ViewChildren(MyButton)
  late QueryList<MyButton> buttons;
  @ViewChild(OtherDisabled)
  late OtherDisabled other;
  @ViewChild(OtherDir)
  late OtherDir otherDir;
  @ViewChild(IdDir)
  late IdDir idDir;
}

@Directive(selector: '[myDir]', exportAs: 'myDir')
class MyDir {
  @Input()
  String? role;
  @Input('dir')
  String? direction;
  @Output('change')
  final changes = EventEmitter<int>();
}

@Directive(selector: '[myDirB]')
class MyDirB {
  @Input('role')
  String? roleB;
}

@Component(template: r'''
<div role="button" dir="rtl" myDir myDirB (change)="counter = counter + $event"></div>
<div role="button" [role]="role()" myDir></div>
<div role="listbox" myDirB *ngIf="role() == 'menu'"></div>
<p *ngFor="let i of [0, 1]"><u role="button" myDir #dir="myDir"></u>role: {{ dir.role }}</p>
''', imports: [MyDir, MyDirB, NgIf, NgFor])
class Attributes {
  final role = signal('menu');
  int counter = 0;
  @ViewChildren(MyDir)
  late QueryList<MyDir> dirs;
  @ViewChildren(MyDirB)
  late QueryList<MyDirB> dirsB;
}

class Surgeon {
  Info? info() => Info();
}

class Info {
  String photoUrl() => 'http://host:1234/a.png';
}

@Component(template: '''
<a title="{{ v[1] }}"></a>
<img title="a{{ v[1] }}b" alt="a{{ v[1] }}b">
<img title="a{{ v[1] }}b{{ v[2] }}c" alt="a{{ v[1] }}b{{ v[2] }}c">
<a title="a{{ v[1] }}b{{ v[2] }}c{{ v[3] }}d{{ v[4] }}e{{ v[5] }}f{{ v[6] }}g{{ v[7] }}h{{ v[8] }}i{{ v[9] }}j{{ v[10] }}"></a>
<img title="{{ (details | async)?.title }}" src="{{ (details | async)?.url }}">
<img src="{{ surgeon?.info()?.photoUrl() }}"><img src="{{ nobody?.info()?.photoUrl() }}">
<b><a href="{{ naughty }}"></a><a href="{{ 'ja' }}{{ 'va' }}script:{{ naughty }}"></a></b>
''', imports: [AsyncPipe])
class Interpolations {
  final v = [for (var i = 0; i <= 10; i++) i];
  final Stream<({String title, String url})> details =
      Stream.multi((c) => c.add((title: 'cool', url: 'http://host/b.png')));
  final Surgeon? surgeon = Surgeon();
  final Surgeon? nobody = null;
  final naughty = 'javascript:alert("x")';
}

// ----- listeners -----

final log = <String>[];

@Directive(selector: '[dirA]')
class DirA {
  @HostListener('click')
  void onClick() => log.add('A');
}

@Directive(selector: '[dirB]', host: {'(click)': 'onClick()', '(document:click)': "onDocumentClick('document')"})
class DirB {
  void onClick() => log.add('B');
  void onDocumentClick(String value) => log.add(value);
}

@Directive(selector: '[throwing]')
class Throwing {
  @HostListener('click')
  void onClick() => throw StateError('clicked');
}

@Directive(selector: '[returning]')
class Returning {
  static Object? value;
  @HostListener('click')
  Object? onClick() => value;
}

@Directive(selector: '[foo]')
class Foo {
  @Input()
  int? foo;
  @Output()
  final fooChange = EventEmitter<int>();
}

class Obj {
  Obj(this.value);
  String value;
}

@Component(template: r'''
<button (click)="add('1'); add('2')"></button>
<button (click)="showing = !showing"></button>
<button (click)="add($any(data['a']) + data['b']!)"></button>
<button (click)="clicked(this.$event, $event)"></button>
<ng-template #t let-obj><button (click)="obj.value = obj.value + '!'; this.message = obj.value"></button></ng-template>
<ng-container *ngTemplateOutlet="t; context: {$implicit: current()}"></ng-container>
<button (click)="comp = cmp"></button><for-cmp #cmp></for-cmp>
<button dirB dirA (click)="add('component')"></button>
<button throwing dirA></button>
<button returning dirA></button>
<button (click)="result"></button>
<u [(foo)]="some" (fooChange)="add('foo ' + $event.toString())"></u>
@if (showing) {@if (true) {<button id="removed" (click)="add('removed')"></button>}}
''', imports: [NgTemplateOutlet, ForCmp, DirA, DirB, Throwing, Returning, Foo])
class Listeners {
  bool showing = true;
  final Map<String, String> data = {'a': 'x', 'b': 'y'};
  // ignore: non_constant_identifier_names
  final int $event = 10;
  Object? message;
  final one = Obj('one');
  final two = Obj('two');
  late final current = signal(one);
  ForCmp? comp;
  Object? result;
  int some = -1;
  @ViewChild(Foo)
  late Foo foo;
  void add(Object? value) => log.add('$value');
  void clicked(int value, DomEvent event) => log.add('$value ${event.type}');
}

@Directive(selector: '[global]')
class GlobalListener {
  @HostListener('document:click')
  void onClick() => log.add('global');
}

@Directive(selector: '[globalTemplate]')
class GlobalTemplate extends GlobalListener implements OnInit {
  final ViewContainerRef container = inject<ViewContainerRef>(ViewContainerRef);
  final TemplateRef<Object?> template = inject<TemplateRef<Object?>>(TemplateRef);
  @override
  void ngOnInit() => container.createEmbeddedView(template, null);
}

@Component(template: '''
<ng-container global><button></button></ng-container>
<ng-template #t global></ng-template>
<div *globalTemplate></div>
''', imports: [GlobalListener, GlobalTemplate])
class GlobalListeners {
  @HostListener('click')
  void onClick() => log.add('host');
  @HostListener('document:click')
  void onDocumentClick() => log.add('document');
}

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(log.clear);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  List<SElement> all(ComponentFixture<Object?> fixture, String selector) =>
      querySelectorAll(fixture.nativeElement, selector).cast();

  test('properties', () {
    final fixture = create(PropertiesNgDef);
    final c = fixture.componentInstance;
    final [span] = all(fixture, 'span');
    List<String?> sources() => [for (final e in all(fixture, 'img, video')) e.getAttribute('src')];
    final [a] = all(fixture, 'a');
    final [aria, interpolated, attribute] = all(fixture, 'button');
    final [i, quoted, escaped] = all(fixture, 'i');
    expect(span.getAttribute('id') ?? '', '');
    expect(sources(), ['', '', '', null]);
    expect(c.field.field, isNull);
    expect(a.getAttribute('href'), startsWith('unsafe:'));
    expect([for (final e in all(fixture, 'input')) e.hasAttribute('required')], [false, true]);
    expect([quoted.getAttribute('id'), escaped.getAttribute('id')], ['{{ id }}', "{{ ' }}"]);
    for (final value in ['a', 'b']) {
      c.value.set(value);
      fixture.detectChanges();
      expect(all(fixture, 'label').single.getAttribute('for'), value);
      expect([c.cmp.forId, c.cmp.ariaLabel, c.cmp.hiddenLabel], [value, value, value]);
      expect(outerHtmlOf(all(fixture, 'for-cmp').single), '<for-cmp></for-cmp>');
      expect([aria.properties['ariaLabel'], aria.properties['ariaHasPopup']], [value, value]);
      expect(interpolated.getAttribute('aria-label'), '$value menu');
      expect(attribute.getAttribute('aria-label'), value);
      expect(i.getAttribute('id'), '_${value}_');
    }
    c.text.set('x');
    final url = TestBed.inject<DomSanitizer>(DomSanitizer).bypassSecurityTrustUrl('javascript:alert("y")');
    c.url.set(url);
    c.source.set(url);
    fixture.detectChanges();
    expect([span.getAttribute('id'), c.field.field], ['x', 'x']);
    expect(sources(), everyElement('javascript:alert("y")'));
    expect(a.getAttribute('href'), 'javascript:alert("y")');
  });

  test('inputs are not set as properties', () {
    final fixture = create(InputsNgDef);
    final c = fixture.componentInstance;
    void check() {
      fixture.detectChanges();
      final [first, second, third, last] = all(fixture, 'button');
      expect([first.hasAttribute('id'), first.hasAttribute('disabled')], [false, false]);
      expect([second.getAttribute('id'), second.hasAttribute('disabled')], ['${c.id()}', false]);
      expect([for (final b in c.buttons) b.disabled, c.other.disabled], [c.disabled(), c.disabled(), c.disabled()]);
      expect(c.otherDir.id, c.id());
      expect([third.hasAttribute('id'), c.idDir.text], [false, c.text()]);
      expect([last.textContent, last.getAttribute('id')], c.disabled() ? ['4', c.text()] : ['5', null]);
    }

    check();
    c.id.set(1);
    c.disabled.set(false);
    c.text.set('two');
    check();
    c.otherDir.clicks.emit(1);
    expect(c.counter, 1);
  });

  test('static attributes set inputs', () {
    final fixture = create(AttributesNgDef);
    final c = fixture.componentInstance;
    final [first, second, third] = all(fixture, 'div');
    expect([first.getAttribute('role'), first.getAttribute('dir'), first.getAttribute('mydir')], ['button', 'rtl', '']);
    expect([second.getAttribute('role'), third.getAttribute('role')], ['button', 'listbox']);
    expect([for (final d in c.dirs) d.role], ['button', 'menu', 'button', 'button']);
    expect(c.dirs.first.direction, 'rtl');
    expect([for (final d in c.dirsB) d.roleB], ['button', 'listbox']);
    expect([for (final p in all(fixture, 'p')) p.textContent], ['role: button', 'role: button']);
    c.dirs.first.changes.emit(3);
    expect(c.counter, 3);
    c.role.set('listbox');
    fixture.detectChanges();
    expect(c.dirs.elementAt(1).role, 'listbox');
    expect(all(fixture, 'div'), [first, second]);
  });

  test('interpolations', () async {
    final fixture = create(InterpolationsNgDef);
    await fixture.whenStable();
    fixture.detectChanges();
    expect([for (final a in all(fixture, 'a[title]')) a.getAttribute('title')], ['1', 'a1b2c3d4e5f6g7h8i9j10']);
    for (final name in ['title', 'alt']) {
      expect([for (final i in all(fixture, 'img[alt]')) i.getAttribute(name)], ['a1b', 'a1b2c'], reason: name);
    }
    final images = all(fixture, 'img[src]');
    expect([for (final i in images) i.getAttribute('src')], ['http://host/b.png', 'http://host:1234/a.png', '']);
    expect(images.first.getAttribute('title'), 'cool');
    expect([for (final a in all(fixture, 'b a')) a.getAttribute('href')], everyElement(startsWith('unsafe:')));
  });

  test('listeners', () {
    final errors = <Object>[];
    TestBed.configureTestingModule(
        providers: [ValueProvider(ErrorHandler, _Errors(errors))], rethrowApplicationErrors: false);
    final fixture = create(ListenersNgDef);
    final c = fixture.componentInstance;
    final [chain, toggle, args, event, context, reference, order, throwing, returning, expression, removed] =
        all(fixture, 'button');
    List<String> click(SElement button) {
      log.clear();
      dispatchEvent(button, 'click');
      return [...log];
    }

    expect(click(chain), ['1', '2', 'document']);
    expect(click(args).first, 'xy');
    expect(click(event).first, '10 click');
    click(context);
    expect([c.message, c.one.value, c.two.value], ['one!', 'one!', 'two']);
    c.current.set(c.two);
    fixture.detectChanges();
    click(context);
    expect([c.message, c.one.value, c.two.value], ['two!', 'one!', 'two!']);
    click(reference);
    expect(c.comp, isNotNull);
    // In the order of `imports`.
    expect(click(order), ['A', 'B', 'component', 'document']);
    expect(click(throwing).first, 'A');
    expect(errors.single, isA<StateError>());
    for (final (value, allowed) in [(null, true), (true, true), (false, false)]) {
      Returning.value = c.result = value;
      for (final button in [returning, expression]) {
        expect(dispatchEvent(button, 'click'), allowed, reason: '$value');
      }
    }
    c.foo.fooChange.emit(42);
    expect(log.last, 'foo 42');
    expect(log.where((l) => l.startsWith('foo')), hasLength(1));
    expect(c.some, 42);

    expect(click(removed).first, 'removed');
    click(toggle);
    expect(c.showing, isFalse);
    fixture.changeDetectorRef.markForCheck();
    fixture.detectChanges();
    expect(click(removed), isNot(contains('removed')));
  });

  test('host and global listeners', () {
    final fixture = create(GlobalListenersNgDef);
    dispatchEvent(all(fixture, 'button').single, 'click');
    expect(log, unorderedEquals(['host', 'document', 'global', 'global', 'global']));
    fixture.destroy();
    log.clear();
    dispatchEvent(fixture.nativeElement, 'click');
    expect(log, isEmpty);
  });
}

class _Errors extends ErrorHandler {
  _Errors(this.errors);
  final List<Object> errors;
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}
