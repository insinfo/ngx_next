// The errors of the template semantics and of the declarations of directives,
// from the specs of angular/packages/compiler-cli/test/ngtsc
// (template_typecheck, authoring_*, ngtsc) and
// src/ngtsc/{typecheck/template_semantics,validation}.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/compiler/ngx/extended_diagnostics.dart';
import 'package:ngx_next/src/compiler/ngx/metadata.dart' show NgxDiagnostic;
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

const _scope = r'''
@Directive(selector: '[two]') class Two { final two = model(1); }
@Directive(selector: '[half]') class HalfIn { final half = input(1); }
@Directive(selector: '[half]') class HalfOut { final halfChange = output<int>(); }
@Directive(selector: '[lone]') class Lone { final lone = input(1); }
@Component(selector: 'dup', template: '') class DupA {}
@Component(selector: 'dup', template: '') class DupB {}
@Component(selector: 'custom', template: '') class Custom { final value = model(''); }
@Directive(selector: '[cva]') class Cva {
  void writeValue(Object? v) {}
  void registerOnChange(Object? f) {}
  void registerOnTouched(Object? f) {}
}
''';

const _classes = {
  'two': 'Two', 'half': 'HalfIn, HalfOut', 'lone': 'Lone', '<dup': 'DupA, DupB', '<custom': 'Custom', 'cva': 'Cva', //
  'formField': 'FormField',
};

void main() {
  late Directory dir;
  setUpAll(() => dir = setUpPackage({'lib/app.dart': ''}));
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// The errors of [source] as `code: source range`.
  List<String> errors(String source, {bool messages = false, ExtendedDiagnosticsOptions? options}) {
    File('${dir.path}/lib/app.dart').writeAsStringSync("import 'package:ngx_next/core.dart';\n"
        "import 'package:ngx_next/common.dart';\nimport 'package:ngx_next/forms.dart';\n$source");
    final diagnostics = Builder(BuildOptions(
            root: dir,
            dirs: const ['lib'],
            printDiagnostics: false,
            useCache: false,
            extendedDiagnostics: options ?? const ExtendedDiagnosticsOptions()))
        .build()
        .diagnostics;
    String range(NgxDiagnostic d) => (d.fileText ?? d.library.source).substring(d.offset, d.end);
    return [
      for (final d in diagnostics)
        if (d.isError) '${d.code}: ${messages ? d.message : range(d)}',
    ];
  }

  List<String> template(String template, {bool messages = false, ExtendedDiagnosticsOptions? options}) {
    final imports = [
      for (final MapEntry(:key, :value) in _classes.entries)
        if (template.contains(key)) value,
    ];
    return errors(
        "$_scope\n@Component(selector: 'app-root', imports: [${imports.join(', ')}], template: r'''$template''')\n"
        "class App { int n = 1; final s = signal(1); List<int> xs = [1]; late final f = form(signal('')); }",
        messages: messages,
        options: options);
  }

  test('a directive cannot extend a component, unless it is abstract', () {
    expect(
        errors('''
@Component(selector: 'a-comp', template: '') class A {}
class Bare extends A {}
@Directive(selector: '[dir]') class Dir extends Bare {}
@Directive() abstract class Abstract extends A {}
@Component(selector: 'b-comp', template: '') class B extends Abstract {}
''', messages: true),
        ['NG0903: Directives cannot inherit Components. Directive Dir is attempting to extend component A']);
  });

  group('template', () {
    const cases = <String, List<String>>{
      // Writes to locals.
      '@for (x of xs; track x) {<b (click)="x = 2"></b>}': ['NG8005: x'],
      '<ng-template let-x><b (click)="n = x; x = 2"></b></ng-template>': ['NG8005: x'],
      '@if (n; as x) {<b (click)="x = 2"></b>}': ['NG8005: x'],
      '@let y = n; <b (click)="y = 2"></b>': ['NG8015: y'],
      '<b #r (click)="r = 2"></b>': ['NG8000: r'],
      '<b (click)="n = 2"></b>': [],
      // Duplicate variables.
      '<ng-template let-x let-x>{{ x }}</ng-template>': ['NG8006: let-x'],
      '<ng-template let-x let-y="x">{{ x + y }}</ng-template>': [],
      // Two-way bindings.
      '<b [(two)]="n"></b>': [],
      '<b [(half)]="n"></b>': ['NG8007: [(half)]="n"'],
      '<b [(lone)]="n"></b>': ['NG8007: [(lone)]="n"'],
      // Track expressions.
      '<b #r></b>@for (x of xs; track r) {}': ['NG8009: r'],
      '<ng-template let-o>@for (x of xs; track o) {}</ng-template>': ['NG8009: o'],
      '@for (x of xs; track y) {@let y = x; {{ y }}}': ['NG8009: y'],
      '@for (x of xs; track r) {<b><i #r></i></b>}': ['NG8009: r'],
      r'@for (x of xs; track $count) {}': [r'NG8009: $count'],
      '@let o = n; @for (x of xs; track o + x) {}': ['NG8009: o'],
      r'@for (x of xs; track $index + x + n) {}': [],
      r'@for (x of xs; let i = $index; track i + x) {}': [],
      // @let.
      '{{ y }}@let y = n;': ['NG8016: y'],
      '@let y = y;': ['NG8016: y'],
      '<b [title]="y"></b>@let y = n;': ['NG8016: y'],
      '<b (click)="n = y"></b>@let y = n;': [],
      '@if (n) {{{ y }}}@let y = n;': [],
      '@let y = n; {{ y }}@if (n) {@let y = 2; {{ y }}}': [],
      '<b><i>{{ y }}</i>@let y = n;</b>': ['NG8016: y'],
      '@let y = n; @let y = 2; {{ y }}': ['NG8017: @let y = 2;'],
      '<b #y></b>@let y = 2; {{ y }}': ['NG8017: @let y = 2;'],
      // Components.
      '<dup></dup>': ['NG8023: dup'],
      // [formField].
      '<input [formField]="f">': [],
      '<input [formField]="f" [value]="n">': ['NG8022: [value]="n"'],
      '<input [formField]="f" [attr.maxlength]="n">': ['NG8022: [attr.maxlength]="n"'],
      '<input [formField]="f" min="1" name="a">': ['NG8022: min="1"', 'NG8022: name="a"'],
      '<textarea [formField]="f" required></textarea>': ['NG8022: required'],
      '<input type="radio" [formField]="f" value="a">': [],
      '<input type="checkbox" [formField]="f" value="a">': ['NG8022: value="a"'],
      '<input type="date" [formField]="f" min="1">': [],
      '<input [type]="n" [formField]="f" min="1">': [],
      '<input cva [formField]="f" min="1">': [],
      '<custom [formField]="f" [value]="n"></custom>': ['NG8022: [value]="n"'],
      '<custom [formField]="f" maxlength="1"></custom>': [],
      '<input [value]="n" min="1">': [],
    };
    cases.forEach((source, expected) {
      test(source, () => expect(template(source), expected));
    });

    test('messages', () {
      expect(template('@for (x of xs; track x) {<b (click)="x = 2"></b>}', messages: true).single,
          "NG8005: Cannot use variable 'x' as the left-hand side of an assignment expression. "
          'Template variables are read-only.');
      expect(template(r'@for (x of xs; let i = $index; track z) {@let z = i;}', messages: true).first,
          "NG8009: Cannot access 'z' inside of a track expression. Only 'x', '\$index', 'i' and properties on the "
          'containing component are available to this expression.');
      expect(template('<dup></dup>', messages: true).single,
          "NG8023: Multiple components match node with tagname dup: 'DupA', 'DupB'.");
      expect(template('<b [(lone)]="n"></b>', messages: true).single,
          allOf(contains("'Lone' directive"), contains("to the 'b' element")));
    });
  });

  group('schemas', () {
    List<String> component(String template, {String schemas = '', bool messages = false}) => errors(
        "$_scope\n@Component(selector: 'app-root', imports: [${template.contains('<custom') ? 'Custom' : ''}], "
        "schemas: [$schemas], template: r'''$template''')\nclass App { int n = 1; final s = signal(1); }",
        messages: messages);

    test('allow unknown elements and properties', () {
      const template = '<x-y [foo]="n"></x-y><nope></nope><b [foo]="n"></b><ng-template [foo]="n"></ng-template>';
      const known = ['NG8001: <nope>', 'NG8002: [foo]="n"', 'NG8002: [foo]="n"'];
      expect(component(template), ['NG8001: <x-y [foo]="n">', 'NG8002: [foo]="n"', ...known]);
      expect(component(template, schemas: 'customElementsSchema'), known);
      expect(component(template, schemas: 'noErrorsSchema'), isEmpty);
    });

    test('two-way bindings of elements', () {
      expect(component('<input [(value)]="n"><x-y [(foo)]="s"></x-y>', schemas: 'customElementsSchema'), isEmpty);
      final generated = File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
      expect(generated, contains("'valueChange'"));
      expect(generated, contains("'fooChange'"));
      expect(component('<b [(foo)]="n"></b>'), ['NG8002: [(foo)]="n"']);
    });

    test('messages', () {
      String message(String template) => component(template, messages: true).single;
      expect(message('<x-y></x-y>'), contains("add 'customElementsSchema' to the '@Component.schemas'"));
      expect(message('<nope></nope>'), contains("add 'noErrorsSchema' to the '@Component.schemas'"));
      expect(message('<custom [foo]="n"></custom>'), "NG8002: Can't bind to 'foo' since it isn't a known property of 'custom'.");
      expect(message('<ng-container [foo]="n"></ng-container>'), contains("add 'CommonModule'"));
    });

    test('must be a list of schemas', () {
      expect(component('', schemas: 'App'), ['NG1010: App']);
      expect(errors("@Component(selector: 'x', template: '', schemas: all)\nclass App {}\nconst all = [noErrorsSchema];"),
          ['NG1010: all']);
    });
  });

  group('host bindings', () {
    const cases = <String, List<String>>{
      "@Directive(selector: '[x]', host: {'[title]': 'n', '[class.a]': 'n > 0', '[attr.foo]': 'n', '[id]': 'n'})": [],
      "@Directive(selector: 'input[x]', host: {'[value]': 'n'})": [],
      "@Directive(selector: 'input[x], b[x]', host: {'[value]': 'n'})": ['NG8002'],
      "@Directive(selector: '[x]', host: {'[value]': 'n'})": ['NG8002'],
      "@Component(selector: 'x-y', template: '', host: {'[foo]': 'n'})": ['NG8002'],
      "@Component(selector: 'x-y', template: '', host: {'[foo]': 'n'}, schemas: [customElementsSchema])": [],
    };
    cases.forEach((annotation, expected) {
      test(annotation, () {
        expect([for (final e in errors('$annotation\nclass App { int n = 1; }')) e.substring(0, 6)], expected);
      });
    });
  });

  group('strictUnclaimedEventNames', () {
    const strict = ExtendedDiagnosticsOptions(strictUnclaimedEventNames: true);
    const cases = <String, List<String>>{
      '<b lone (loneChanged)="n"></b>': ['NG8030: loneChanged'],
      '<b two (twoChange)="n"></b>': [],
      '<b lone (click)="n" (my-event)="n" (custom)="n" (webkitAnimationEnd)="n"></b>': [],
      // Without directives any event may be a custom one.
      '<b (loneChanged)="n"></b>': [],
      '<b lone (window:loneChanged)="n"></b>': [],
    };
    cases.forEach((source, expected) {
      test(source, () {
        expect(template(source, options: strict), expected);
        expect(template(source), isEmpty);
      });
    });

    test('is read from ngx.json', () {
      final config = File('${dir.path}/ngx.json');
      addTearDown(config.deleteSync);
      bool load(String json) {
        config.writeAsStringSync(json);
        return loadExtendedDiagnostics(dir.path).strictUnclaimedEventNames;
      }

      expect(load('{}'), isFalse);
      expect(load('{"strictUnclaimedEventNames": true}'), isTrue);
      expect(load('{"strictUnclaimedEventNames": true, "extendedDiagnostics": {}}'), isTrue);
      expect(() => load('{"strictUnclaimedEventNames": 1}'), throwsFormatException);
    });
  });

  group('declaration', () {
    const cases = <String, List<String>>{
      '@Input() final a = input(1);': ['NG1050: @Input()'],
      '@Input() final a = model(1);': ['NG1050: @Input()'],
      '@Output() final a = output<int>();': ['NG1050: @Output()'],
      '@Output() final a = model(1);': ['NG1050: @Output()'],
      "@ViewChild('a') final a = viewChild<Object>('a');": ["NG1050: @ViewChild('a')"],
      "@ViewChild('a') @ContentChild('b') Object? q;": ["NG1006: @ContentChild('b')"],
      "@Input() @ViewChild('a') Object? q;": ["NG1006: @ViewChild('a')"],
      'final _a = input(1);': ['NG1053: final _a = input(1);'],
      'final _a = output<int>();': ['NG1053: final _a = output<int>();'],
      "final a = input(1); final b = input(1, alias: 'a');": ["NG1054: final b = input(1, alias: 'a');"],
      "final a = input(1); @Input('a') int? b;": ["NG1054: @Input('a') int? b;"],
      "final a = output<int>(); final b = output<int>(alias: 'a');": ["NG1054: final b = output<int>(alias: 'a');"],
      'final a = model(1); final aChange = output<int>();': ['NG1054: final aChange = output<int>();'],
      'final a = input(1); final b = output<int>(alias: "a");': [],
      'static final a = input(1);': ['NG1100: static final a = input(1);'],
      'static final a = output<int>();': ['NG1100: static final a = output<int>();'],
      '@Input() static int a = 1;': ['NG1100: @Input() static int a = 1;'],
      "static final a = viewChild<Object>('a');": ["NG1100: static final a = viewChild<Object>('a');"],
      // Dart allows annotations on both accessors.
      "@HostBinding('title') int get a => 1; @Input() set a(int v) {}": [],
    };
    cases.forEach((members, expected) {
      test(members, () => expect(errors("@Component(selector: 'x', template: '')\nclass App { $members }"), expected));
    });

    test('in the annotation and in an initializer', () {
      expect(errors("@Directive(selector: '[x]', inputs: ['a'], outputs: ['b: c'])\n"
          'class App { final a = input(1); final b = output<int>(); }'),
          ['NG1051: final a = input(1);', 'NG1051: final b = output<int>();']);
    });

    test('several annotations', () {
      expect(errors("@Component(selector: 'x', template: '')\n@Directive(selector: 'y')\nclass App {}"),
          ["NG1006: @Directive(selector: 'y')"]);
      expect(errors("@Pipe(name: 'x')\n@Injectable()\nclass App { int transform(int x) => x; }"), isEmpty);
    });

    test('an empty selector', () {
      expect(errors("@Directive(selector: '')\nclass App {}"), ["NG2004: @Directive(selector: '')"]);
    });
  });

  group('@Service', () {
    const cases = <String, List<String>>{
      '@Service() class A {}': [],
      '@Service(autoProvided: false) class A { A(); }': [],
      '@Service(autoProvided: !true) class A {}': ['NG1010: !true'],
      "@Service() @Pipe(name: 'x') class A { int transform(int x) => x; }": ["NG1006: @Pipe(name: 'x')"],
      '@Injectable() @Service() class A {}': ['NG1006: @Injectable()'],
      '@Service() class A { A(ElementRef ref); }': ['NG2028: A'],
      '@Service() class A { A([int? x]); }': ['NG2028: A'],
      '@Service() class A { A(); A.of(int x); }': [],
    };
    cases.forEach((source, expected) => test(source, () => expect(errors(source), expected)));
  });

  group('initializer APIs outside initializers', () {
    const component = "@Component(selector: 'x', template: '')";
    const cases = <String, List<String>>{
      '$component class App { App() { input(1); } }': ['NG8110: input(1)'],
      '$component class App { late final Object a; App() { a = input.required<int>(); } }': [
        'NG8110: input.required<int>()'
      ],
      '$component class App { final a = [input(1)]; }': ['NG8110: input(1)'],
      '$component class App { final a = computed(() => viewChild<Map<int, List<int>>>("a")); }': [
        'NG8110: viewChild<Map<int, List<int>>>("a")'
      ],
      'class App { final a = input(1); }': ['NG8110: input(1)'],
      'final a = output<int>();': ['NG8110: output<int>()'],
      '$component class App { final a = input(1); late final b = model(1); }': [],
      // Other functions with the name of an API.
      'int input(int x) => x; final a = input(1);': [],
      'void f(int Function(int) input) { input(1); }': [],
      'class Log { void output(String s) {} void f() { output("a"); this.output("b"); } }': [],
      'void f(Map m) { m.input(1); print("input(1)"); /* input(1) */ }': [],
    };
    cases.forEach((source, expected) {
      test(source, () => expect(errors(source), expected));
    });
  });

  group('reads of required inputs in the constructor', () {
    const cases = <String, List<String>>{
      'App() { a(); }': ['NG8118: a'],
      'App() { print(this.a()); }': ['NG8118: this.a'],
      'App() { if (a() > 1) {} }': ['NG8118: a'],
      'App() { switch (later.hashCode) { case 1: a(); } }': ['NG8118: a'],
      'App() { effect(() { a(); }); effect(() => print(a())); later(a); }': [],
      'App() { void f() { a(); } f(); }': [],
      'App(@Inject(Object) int Function() a) { a(); }': [],
      'App() { final a = () => 1; a(); }': [],
      'App() { other.a(); } final other = Other();': [],
      'late final b = a();': [],
      'App() { o(); }': [],
    };
    cases.forEach((members, expected) {
      test(members, () {
        expect(
            errors('class Other { void a() {} }\nvoid later(Object? x) {}\n'
                "@Component(selector: 'x', template: '')\n"
                'class App { final a = input.required<int>(); final o = input(1); $members }'),
            expected);
      });
    });
  });
}
