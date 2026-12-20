// Malformed templates and metadata are reported: the compiler does not throw.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  setUp(() => dir = setUpPackage({'lib/app.dart': ''}));
  tearDown(() => dir.deleteSync(recursive: true));

  List<String> errors(String source) {
    File('${dir.path}/lib/app.dart').writeAsStringSync("import 'package:ngx_next/core.dart';\n$source");
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    return [
      for (final d in stats.diagnostics)
        if (d.isError) d.message,
    ];
  }

  List<String> templateErrors(String template) =>
      errors("@Component(selector: 'app-root', template: r'''$template''')\nclass AppComponent { Object? b; }");

  final reported = {
    '<![CDATA[ x': 'Unexpected character "EOF"',
    '<![CDATA[': 'Unexpected character "EOF"',
    '<link rel="stylesheet" href="x">': "Could not read style 'x'",
    '<link rel="stylesheet" href="dir.d/x">': "Could not read style 'dir.d/x'",
    '<p [:a]="b"></p>': "Can't bind to ':a'",
    '@let = 1;': 'Invalid @let declaration. Declaration must have a name.',
    '@let': 'Incomplete @let declaration',
    '@let x': 'Incomplete @let declaration "x"',
    '@if': 'Incomplete block "if"',
    '@if () {}': 'Conditional block does not have an expression',
    '@for () {}': '@for loop does not have an expression',
    '@switch {}': '@switch block must have exactly one parameter',
    '<p (click)="></p>': '',
    '</p>': 'Unexpected closing tag "p"',
    '{a, plural': '',
    '{a, plural, other {': '',
    '<p [(a)]="1"></p>': '',
    '<p #></p>': '',
  };
  reported.forEach((template, message) {
    test('reports $template', () {
      final found = templateErrors(template);
      expect(found, isNotEmpty);
      expect(found.join('\n'), contains(message));
    });
  });

  // Accepted, as Angular does, or reported: only a crash is wrong.
  for (final template in [
    '<p *></p>',
    '<p []="b"></p>',
    '{{ ',
    '<',
    '<>',
    '</',
    '<!',
    '<!--',
    '<?',
    '&',
    '&#;',
    '&#xZZ;',
    '<p',
    '<p a',
    '<p a=',
    '<p a="',
    '<:a></:a>',
    '<:a:></:a:>',
    '<::></::>',
    '<:svg:></:svg:>',
    '<p :a="1"></p>',
    '<p :a:="1"></p>',
    '<p ::="1"></p>',
    '<p [attr.]="b"></p>',
    '<p [attr.:a]="b"></p>',
    '<p [class.]="b"></p>',
    '<p [style.]="b"></p>',
    '<p [style.a.]="b"></p>',
    '<p ()="b"></p>',
    '<p (a.)="b"></p>',
    '<p (window:)="b"></p>',
    '<p (:a)="b"></p>',
    '<p [()]="b"></p>',
    '<p bind-="b"></p>',
    '<p on-="b"></p>',
    '<p bindon-="b"></p>',
    '<p let-="b"></p>',
    '<p ref-></p>',
    '<ng-template let-></ng-template>',
    '<ng-content select=":not(:not(a))"></ng-content>',
    '<ng-content select=""></ng-content>',
    '<ng-content select="["></ng-content>',
    '<ng-content select=","></ng-content>',
    '<p ngProjectAs=":not(:not(a))"></p>',
    '<p ngProjectAs=""></p>',
    '<p *a="let"></p>',
    '<p *a="let ;"></p>',
    '<p *a="let x ="></p>',
    '<p *a=";"></p>',
    '<link rel="stylesheet">',
    '<link rel="stylesheet" href="">',
    '<link rel="stylesheet" href="%">',
    '<style>{</style>',
    '<style>',
    '<script>',
    '<textarea>',
    '@',
    '@{}',
    '@ {}',
    '@if {',
    '@if (b) {',
    '@if (b; as) {}',
    '@if (b; as ) {}',
    '@else {}',
    '@for (a) {}',
    '@for (a of) {}',
    '@for (a of b) {}',
    '@for (a of b; track) {}',
    '@for (a of b; let; track a) {}',
    '@for (a of b; let x; track a) {}',
    '@for (a of b; let x =; track a) {}',
    '@switch () {}',
    '@switch (b) { @case {} }',
    '@switch (b) { @case () {} }',
    '@switch (b) { x }',
    '@defer (on) {}',
    '@defer (on ) {}',
    '@defer (on viewport() {}',
    '@defer (on timer()) {}',
    '@defer (on timer(x)) {}',
    '@defer (when) {}',
    '@defer {} @placeholder (minimum) {}',
    '@defer {} @loading (after x) {}',
    '@let x =',
    '@let x =;',
    '@let x = ;',
    '@let 1 = 1;',
    '{{}}',
    '{{ | }}',
    '{{ b | }}',
    '{{ b ? }}',
    '{{ b[ }}',
    '{{ ` }}',
    '{{ `\${` }}',
    '{,,}',
    '{b, plural, }',
    '{b, plural, =0}',
    '{b, select, other {{b}}}',
    '<p i18n="@@"></p>',
    '<p i18n="|"></p>',
    '<p i18n-></p>',
    '<!-- i18n -->',
    '<!-- /i18n -->',
    '<svg><foreignObject><p></svg>',
    '<table><tr><td></table>',
    '\u0000',
  ]) {
    test('does not throw for $template', () => templateErrors(template));
  }

  group('selectors', () {
    test('invalid ones are reported once, at the class that has them', () {
      for (final selector in [':not(:not(a))', ':not(a,b)']) {
        final source = "@Component(selector: '$selector', template: '') class X {}";
        expect(errors(source).single, contains('Invalid selector "$selector" of X: '));
        expect(errors("$source\n@Component(selector: 'b', imports: [X], template: '<b></b><a></a>') class Y {}"),
            contains(contains('Invalid selector "$selector" of X: ')));
      }
    });

    for (final selector in ['', ' ', ',', '[', ']', '[]', ':not', ':not(', ':not()', '.', '#', '*', 'a b', 'a,,b', '[a=', '[a="']) {
      test('"$selector" does not throw', () {
        errors("@Component(selector: '$selector', template: '') class X {}\n"
            "@Component(selector: 'b', imports: [X], template: '<a></a>') class Y {}");
      });
    }
  });
}
