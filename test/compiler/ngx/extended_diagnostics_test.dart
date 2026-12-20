// The extended template diagnostics and the required inputs, from the specs of
// angular/packages/compiler-cli/src/ngtsc/typecheck/extended/test/checks and
// compiler-cli/test/ngtsc/{template_typecheck,extended_template_diagnostics}_spec.ts.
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
@Directive(selector: '[featureFlag]')
class FeatureFlag { @Input() Object? featureFlag; }

@Directive(selector: '[takesSignal]')
class TakesSignal { final takesSignal = input<Object?>(null); }

@Directive(selector: '[needs]')
class Needs { final needs = input.required<int>(); final also = input.required<int>(alias: 'too'); }

@Directive()
class HostDir { final size = input.required<int>(); }

@Component(selector: 'card', template: '<ng-content select="title"></ng-content><ng-content></ng-content>')
class Card { final label = input<String>(''); }

@Component(selector: 'req', template: '', hostDirectives: [HostDirective(HostDir, inputs: ['size: width'])])
class Req { final label = input.required<String>(); final value = model.required<int>(); }

@Pipe(name: 'shout')
class ShoutPipe { String transform(Object? v) => '$v'; }

class Base { final inherited = signal(1); final hidden = signal(1); }
''';

void main() {
  late Directory dir;
  setUpAll(() => dir = setUpPackage({'lib/app.dart': ''}));
  tearDownAll(() => dir.deleteSync(recursive: true));

  List<NgxDiagnostic> build(String source,
      {ExtendedDiagnosticsOptions options = const ExtendedDiagnosticsOptions()}) {
    File('${dir.path}/lib/app.dart').writeAsStringSync(
        "import 'package:ngx_next/core.dart';\nimport 'package:ngx_next/common.dart';\n$source");
    return Builder(BuildOptions(
            root: dir, dirs: const ['lib'], printDiagnostics: false, useCache: false, extendedDiagnostics: options))
        .build()
        .diagnostics;
  }

  String sourceOf(NgxDiagnostic d) => (d.fileText ?? d.library.source).substring(d.offset, d.end);

  /// The diagnostics of [template] as `code: source`.
  List<NgxDiagnostic> check(String template,
      {String members = '',
      String imports = '',
      String args = '',
      ExtendedDiagnosticsOptions options = const ExtendedDiagnosticsOptions()}) {
    const all = {
      'FeatureFlag': 'featureFlag', 'TakesSignal': 'takesSignal', 'Needs': 'needs', 'Card': '<card', //
      'Req': '<req', 'ShoutPipe': '| shout',
    };
    final used = [
      for (final MapEntry(:key, :value) in all.entries)
        if (template.contains(value)) key,
      if (imports.isNotEmpty) imports,
    ];
    return build(
        "$_scope\n@Component(selector: 'app-root', imports: [${used.join(', ')}], $args template: r'''$template''')\n"
        'class AppComponent extends Base {\n$members\n}',
        options: options);
  }

  List<String> codes(List<NgxDiagnostic> diagnostics) => [for (final d in diagnostics) '${d.code}: ${sourceOf(d)}'];

  /// Templates and the diagnostics (`code: source`) expected for them.
  void cases(String members, Map<String, List<String>> expected) {
    expected.forEach((template, diagnostics) {
      test(template, () => expect(codes(check(template, members: members)), diagnostics));
    });
  }

  group('required inputs (NG8008)', () {
    test('of components, directives and host directives', () {
      final found = check('<req></req><p [needs]="1"></p>');
      expect([for (final d in found) (d.isError, sourceOf(d), d.message)], [
        (true, 'req', "Required input 'width' from directive HostDir must be specified."),
        (true, 'req', "Required inputs 'label', 'value' from component Req must be specified."),
        (true, 'p', "Required input 'too' from directive Needs must be specified."),
      ]);
    });
    cases('int n = 1;', {
      '<req label="a" [(value)]="n" [width]="1"></req>': [],
      '<ng-template [needs]="1" [too]="2"></ng-template>': [],
      '<ng-template [needs]="1"></ng-template>': ['NG8008: ng-template'],
      '<ng-container [needs]="1"></ng-container>': ['NG8008: ng-container'],
      '<p *needs="1; too: 2"></p>': ['NG8008: p', 'NG8002: too: 2'],
      '<req [attr.label]="n" [value]="1" [width]="1"></req>': ['NG8008: req'],
    });
  });

  group('invalidBananaInBox', () {
    cases('String n = "a"; final s = signal("");', {
      '<card ([label])="n"></card>': ['NG8101: ([label])="n"'],
      '<card ([label])="n == \'a\' ? \'b\' : \'c\'"></card>': ['NG8101: ([label])="n == \'a\' ? \'b\' : \'c\'"'],
      '<card [label]="n"></card>': [],
    });
    test('explains the fix', () {
      expect(check('<card ([label])="n"></card>', members: 'String n = "";').single.message,
          'In the two-way binding syntax the parentheses should be inside the brackets, ex. \'[(label)]="n"\'. '
          'Find more at https://angular.dev/extended-diagnostics/NG8101');
    });
  });

  group('textAttributeNotBinding', () {
    cases('', {
      '<div attr.id="bar"></div>': ['NG8104: attr.id="bar"'],
      '<div style.margin-right.px="5"></div>': ['NG8104: style.margin-right.px="5"'],
      '<div class.blue="true"></div>': ['NG8104: class.blue="true"'],
      '<div [attr.id]="1"></div>': [],
    });
    test('explains the fix', () {
      String message(String template) => check(template).single.message.split(' Find more').first;
      expect(message('<div attr.id="bar"></div>'),
          "Static attributes should be written without the 'attr.' prefix. For example, id=\"bar\".");
      expect(message('<div class.blue="true"></div>'),
          "Attribute, style, and class bindings should be enclosed with square braces. For example, '[class.blue]=\"true\"'.");
      expect(message('<div style.width="5px"></div>'), contains("'[style.width]=\"'5px'\"'"));
    });
  });

  group('structural directives', () {
    cases('final xs = [1];', {
      '<p *ngIf="true"></p>': ['NG8103: ngIf'],
      '<p *ngFor="let x of xs">{{ x }}</p>': ['NG8103: ngFor'],
      '<p *ngSwitchDefault></p>': ['NG8103: ngSwitchDefault'],
      '<p *missing="true"></p>': ['NG8116: missing'],
      '<p *featureFlag="true"></p>': [],
      '<ng-template [featureFlag]="1"></ng-template>': [],
    });
    test('imported', () {
      expect(check('<p *ngIf="true"></p>', imports: 'NgIf'), isEmpty);
      expect(
          codes(check('<p *ngFor="thing of xs"></p>', members: 'final xs = [1]; Object? thing;', imports: 'NgFor')),
          contains(startsWith('NG8105: ')));
      expect(
          check('<ng-template #t let-x>{{ x }}</ng-template><ng-container *ngFor="let x of xs; template: t"></ng-container>',
              members: 'final xs = [1];', imports: 'NgFor'),
          isEmpty);
    });
  });

  group('suffixNotSupported', () {
    cases('', {
      '<div [attr.width.px]="1"></div>': ['NG8106: attr.width.px'],
      '<div [attr.width.%]="1"></div>': ['NG8106: attr.width.%'],
      '<div [style.width.px]="1"></div>': [],
      '<div [attr.width]="1"></div>': [],
    });
  });

  group('skipHydrationNotStatic', () {
    cases('', {
      '<card [ngSkipHydration]="true"></card>': [
        'NG8002: [ngSkipHydration]="true"', 'NG8108: [ngSkipHydration]="true"', //
      ],
      '<card ngSkipHydration="false"></card>': ['NG8108: ngSkipHydration="false"'],
      '<card ngSkipHydration="true"></card>': [],
      '<card ngSkipHydration></card>': [],
    });
  });

  group('interpolatedSignalNotInvoked', () {
    cases('''
final s = signal(1);
final ro = signal(1).asReadonly();
Signal<int> get getter => s;
Signal<int>? nullable;
final c = computed(() => 1);
final i = input(1);
final r = input.required<int>();
final m = model(1);
final plain = 1;
final hidden = 1;
bool flag = true;
int apply(Signal<int> s) => 1;
''', {
      '{{ s }}': ['NG8109: s'],
      '{{ s() }}': [],
      '{{ !s }}': ['NG8109: s'],
      '{{ getter }}{{ c }}{{ i }}{{ r }}{{ m }}': [
        'NG8109: getter', 'NG8109: c', 'NG8109: i', 'NG8109: r', 'NG8109: m', //
      ],
      '{{ nullable }}{{ plain }}{{ hidden }}': [],
      '{{ inherited }}': ['NG8109: inherited'],
      '{{ apply(s) }}': [],
      '{{ s.set }}{{ s.asReadonly }}': ['NG8109: s', 'NG8109: s'],
      '<p id="{{ s }}"></p>': ['NG8109: s'],
      '<p [id]="s"></p>': ['NG8109: s'],
      '<p [id]="s()"></p>': [],
      '<p [class.a]="s"></p>': ['NG8109: s'],
      '<p [style.width]="s"></p>': ['NG8109: s'],
      '<p [attr.role]="s"></p>': ['NG8109: s'],
      '<p [class.a]="!s"></p>': ['NG8109: s'],
      '<p [style.width]="flag ? s : c()"></p>': ['NG8109: s'],
      '<p [style.width]="(s)"></p>': ['NG8109: s'],
      '<p [style.width]="s!"></p>': ['NG8109: s'],
      '<p [takesSignal]="s"></p>': [],
      '<p [takesSignal]="s" [id]="s"></p>': ['NG8109: s'],
      '@if (s) {}': ['NG8109: s'],
      '@if (!s) {}': ['NG8109: s'],
      '@if (s()) {}': [],
      '@if (nullable) {}': [],
      '@switch (s) { @case (1) {} }': ['NG8109: s'],
      '@let x = s; {{ x }}': ['NG8109: x'],
      '@let x = s; {{ x() }}': [],
      '@let s = 1; {{ s }}': [],
      '@for (s of [1]; track s) { {{ s }} }': [],
    });
  });

  group('functions', () {
    cases('void run() {} int track(int x) => x; int get value => 1; bool flag = true;', {
      '<button (click)="run()"></button>': [],
      '<button (click)="run"></button>': ['NG8111: (click)="run"'],
      '<button (click)="() => 1"></button>': ['NG8111: (click)="() => 1"'],
      '<button (click)="flag ? run : run()"></button>': ['NG8111: (click)="flag ? run : run()"'],
      '<button #run (click)="run"></button>': [],
      '{{ run }}': ['NG8117: run'],
      '{{ value }}': [],
      '@for (x of [1]; track track) {}': ['NG8115: @for (x of [1]; track track) {'],
      '@for (x of [1]; track track(x)) {}': [],
    });
  });

  group('unusedLetDeclaration', () {
    cases('int n = 1; void use(Object? x) {}', {
      '@let a = n;': ['NG8112: @let a = n;'],
      '@let a = n; @let b = a;': ['NG8112: @let b = a;'],
      '@let a = n; {{ a }}': [],
      '@let a = n; @if (n == 1) { @for (x of [1]; track x) { {{ a }} } }': [],
      '@let a = n; <button (click)="use(a)"></button>': [],
      '@let a = n; @if (true) { @let a = 2; {{ a }} }': ['NG8112: @let a = n;'],
      '@let a = n; <p i18n>hi {{ a }}</p>': [],
      '@let a = n; <p i18n>{a, plural, other {x}}</p>': [],
      '@let a = n; <p i18n>{n, plural, other {x {{ a }}}}</p>': [],
      '@let a = n; @defer (when a == 1) {}': [],
      '@let a = n; @switch (n) { @case (a) {} }': [],
    });
  });

  group('unparenthesizedNullishCoalescing', () {
    cases('bool? a; bool b = true;', {
      "{{ a ?? b || b }}": ['NG8114: a ?? b || b'],
      "{{ (a ?? b) || b }}": [],
      "{{ b && b }}": [],
      "{{ -1 || -2 }}": [],
    });
  });

  group('numericCssPropertyRequiresUnit', () {
    cases('int n = 1;', {
      '<p [style.width]="200"></p>': ['NG8119: style.width'],
      '<p [style.fontSize]="-2"></p>': ['NG8119: style.fontSize'],
      '<p [style.width]="\'200\'"></p>': ['NG8119: style.width'],
      '<p [style.width]="\'200px\'"></p>': [],
      '<p [style.width]="\'\'"></p>': [],
      '<p [style.width]="0"></p>': [],
      '<p [style.width.px]="200"></p>': [],
      '<p [style.opacity]="1"></p>': [],
      '<p [style.width]="n"></p>': [],
    });
  });

  group('controlFlowPreventingContentProjection', () {
    cases('', {
      '<card>@if (true) {<title></title> text}</card>': ['NG8011: <title>'],
      '<card>@if (true) {<title></title>}</card>': [],
      '<card>@if (true) { <title></title> }</card>': [],
      '<card>@if (true) {<ng-container ngProjectAs="title"><title></title>text</ng-container>}</card>': [],
      '<card>@for (x of [1]; track x) {<title></title><b></b>} @empty {<title></title><b></b>}</card>': [
        'NG8011: <title>', 'NG8011: <title>', //
      ],
      '<card>@switch (1) { @case (1) {<b></b><title></title>} }</card>': ['NG8011: <title>'],
      '<card>@if (true) {<b></b><i></i>}</card>': [],
      '<div>@if (true) {<title></title><b></b>}</div>': [],
    });
  });

  group('deferTriggerMisconfiguration', () {
    cases('bool a = true; bool b = true;', {
      '@defer (on immediate; on timer(1s)) {x}': ['NG8021: @defer (on immediate; on timer(1s)) {x}'],
      '@defer (on immediate; prefetch on idle) {x}': ['NG8021: @defer (on immediate; prefetch on idle) {x}'],
      '@defer (prefetch on idle) {x}': ['NG8021: @defer (prefetch on idle) {x}'],
      '@defer (on timer(1s); prefetch on timer(2s)) {x}': ['NG8021: prefetch on timer(2s)'],
      '@defer (on timer(2s); prefetch on timer(1s)) {x}': [],
      '@defer (on idle; prefetch on idle) {x}': ['NG8021: prefetch on idle'],
      '@defer (when a; prefetch when a) {x}': ['NG8021: prefetch when a'],
      '@defer (when a; prefetch when b) {x}': [],
      '<button #x></button><button #y></button>@defer (on hover(x); prefetch on hover(x)) {x}': [
        'NG8021: prefetch on hover(x)'
      ],
      '<button #x></button><button #y></button>@defer (on hover(x); prefetch on hover(y)) {x}': [],
    });
  });

  group('unusedStandaloneImports (NG8113)', () {
    test('reports the entries the template does not use', () {
      final found = check('<card></card>{{ 1 | shout }}', imports: 'FeatureFlag, Req');
      expect([for (final d in found) (d.isError, sourceOf(d), d.message)], [
        (false, 'FeatureFlag', 'FeatureFlag is not used within the template of AppComponent'),
        (false, 'Req', 'Req is not used within the template of AppComponent'),
      ]);
    });
    test('reports the list when nothing is used', () {
      final found = check('', imports: 'FeatureFlag, ShoutPipe');
      expect([for (final d in found) (sourceOf(d), d.message)], [('imports', 'All imports are unused')]);
    });
    test('accepts directives used in blocks and shared lists', () {
      expect(check('@if (true) { @defer { <p *featureFlag="1"></p> } }'), isEmpty);
      expect(
          build("$_scope\nconst shared = [FeatureFlag, Card];\n@Component(selector: 'a', imports: [shared], template: '')\n"
              'class A {}'),
          isEmpty);
    });
  });

  group('categories', () {
    const template = '@let a = 1; <div attr.id="x"></div>';
    List<(String?, bool)> found(ExtendedDiagnosticsOptions options) =>
        [for (final d in check(template, options: options)) (d.code, d.isError)]..sort((a, b) => a.$1!.compareTo(b.$1!));

    test('default, by check, and suppressed', () {
      expect(found(const ExtendedDiagnosticsOptions()), [('NG8104', false), ('NG8112', false)]);
      expect(found(const ExtendedDiagnosticsOptions(defaultCategory: DiagnosticCategory.error)),
          [('NG8104', true), ('NG8112', true)]);
      expect(found(const ExtendedDiagnosticsOptions(defaultCategory: DiagnosticCategory.suppress)), isEmpty);
      expect(
          found(const ExtendedDiagnosticsOptions(
              defaultCategory: DiagnosticCategory.suppress,
              checks: {ExtendedDiagnostic.unusedLetDeclaration: DiagnosticCategory.error})),
          [('NG8112', true)]);
    });

    test('are read from ngx.json', () {
      final config = File('${dir.path}/ngx.json');
      addTearDown(config.deleteSync);
      ExtendedDiagnosticsOptions load(String json, [List<String> configurations = const []]) {
        config.writeAsStringSync(json);
        return loadExtendedDiagnostics(dir.path, configurations: configurations);
      }

      expect(load('{}').categoryOf(ExtendedDiagnostic.invalidBananaInBox), DiagnosticCategory.warning);
      const source = '{"extendedDiagnostics": {"defaultCategory": "error", "checks": {"unusedLetDeclaration": "suppress"}}, '
          '"configurations": {"dev": {"extendedDiagnostics": {"defaultCategory": "suppress"}}}}';
      final options = load(source);
      expect(options.categoryOf(ExtendedDiagnostic.unusedLetDeclaration), DiagnosticCategory.suppress);
      expect(options.categoryOf(ExtendedDiagnostic.invalidBananaInBox), DiagnosticCategory.error);
      expect(load(source, ['dev']).defaultCategory, DiagnosticCategory.suppress);

      Matcher fails(String message) =>
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(message)));
      expect(() => load('{"extendedDiagnostics": {"checks": {"nope": "error"}}}'), fails('extendedDiagnostics.checks.nope'));
      expect(() => load('{"extendedDiagnostics": {"defaultCategory": "info"}}'), fails('warning, error or suppress'));
    });
  });

  test('AngularDart templates are not checked', () {
    File('${dir.path}/lib/app.dart').writeAsStringSync('''
import 'package:ngx_next/compat/ngdart/angular.dart';
@Component(selector: 'a', template: '<button (click)="run"></button><div attr.id="x"></div>')
class A { void run() {} }
''');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false, useCache: false)).build();
    expect(stats.diagnostics, isEmpty);
  });
}
