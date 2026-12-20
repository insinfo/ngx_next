import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/check.dart';
import 'package:ngx_next/src/language_service/api.dart';
import 'package:test/test.dart';

import 'fixture_files.dart';
import 'support.dart';

void main() {
  late Fixture f;
  const rel = 'lib/app.dart';

  setUp(() {
    f = Fixture({
      'lib/widgets.dart': widgetsDart,
      'lib/other.dart': otherDart,
      'lib/ext.html': '<p>{{ title }}</p>\n<x-unknown></x-unknown>\n',
      'lib/ext.dart': r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'ext-cmp', templateUrl: 'ext.html')
class Ext {
  String title = '';
}
""",
    });
  });

  tearDown(() => f.dispose());

  String appWith(String template, {String imports = 'Counter, ShoutPipe'}) => """
import 'package:ngx_next/core.dart';

import 'widgets.dart';

@Component(
  selector: 'app-root',
  imports: [$imports],
  template: '''$template''',
)
class App {
  String title = 'Hello';
  final count = signal(0);
}
""";

  List<LsDiagnostic> diagnose(String source) {
    f.write(rel, source);
    f.service.fileChangedOnDisk(f.path(rel));
    return f.service.getDiagnostics(f.path(rel));
  }

  LsDiagnostic only(List<LsDiagnostic> ds, String code) {
    final matching = ds.where((d) => d.code == code).toList();
    expect(matching, hasLength(1), reason: '$ds');
    return matching.single;
  }

  test('clean template has no diagnostics', () {
    expect(diagnose(appWith('<x-counter label="a"></x-counter>{{ title | shout }}')), isEmpty);
  });

  test('unknown element (compiler NG8001) is mapped to the tag', () {
    final d =
        only(diagnose(appWith('<x-counter label="a"></x-counter><x-nope></x-nope>{{ title | shout }}')), 'NG8001');
    expect(d.severity, LsSeverity.error);
    expect(f.textAt(rel, d.range), '<x-nope>');
  });

  test('compiler diagnostics map through escapes and raw strings', () {
    // `\n` escape and unicode escapes before the error shift decoded offsets.
    final src =
        appWith(r'<p title="\u0041\u{42}">\n</p><x-counter label="a"></x-counter><x-nope></x-nope>{{ title | shout }}');
    final d = only(diagnose(src), 'NG8001');
    expect(f.textAt(rel, d.range), '<x-nope>');
    final raw = appWith('<x-counter label="a"></x-counter><x-nope></x-nope>{{ title | shout }}')
        .replaceFirst("template: '''", "template: r'''");
    expect(f.textAt(rel, only(diagnose(raw), 'NG8001').range), '<x-nope>');
  });

  test('missing pipe (NG8004)', () {
    final d =
        only(diagnose(appWith('<x-counter label="a"></x-counter>{{ title | shout }}{{ title | lower }}')), 'NG8004');
    expect(f.textAt(rel, d.range), 'title | lower');
  });

  test('missing required input (NG8008)', () {
    final d = only(diagnose(appWith('<x-counter></x-counter>{{ title | shout }}')), 'NG8008');
    expect(d.message, "Required input 'label' from component Counter must be specified.");
    expect(f.textAt(rel, d.range), 'x-counter');
  });

  test('invalid banana in box (NG8101)', () {
    final d =
        only(diagnose(appWith('<x-counter label="a" ([count])="count"></x-counter>{{ title | shout }}')), 'NG8101');
    expect(d.severity, LsSeverity.warning);
    expect(d.message, contains("'[(count)]=\"count\"'"));
  });

  test('unused standalone imports (NG8113)', () {
    final ds = diagnose(appWith('{{ title | shout }}'));
    final d = only(ds, 'NG8113');
    expect(d.message, 'Counter is not used within the template of App');
    expect(f.textAt(rel, d.range), 'Counter');
    final all = only(diagnose(appWith('<p></p>')), 'NG8113');
    expect(all.message, 'All imports are unused');
    expect(f.textAt(rel, all.range), 'imports');
  });

  test('missing component member (NGX2339)', () {
    final d = only(diagnose(appWith('<x-counter label="a"></x-counter>{{ title | shout }}{{ nope }}')), 'NGX2339');
    expect(d.message, "Property 'nope' does not exist on type 'App'.");
    expect(f.textAt(rel, d.range), 'nope');
  });

  test('external templates report in the .html file', () {
    final html = f.path('lib/ext.html');
    final ds = f.service.getDiagnostics(html);
    final d = only(ds, 'NG8001');
    expect(f.textAt('lib/ext.html', d.range), '<x-unknown>');
    expect(f.service.getDiagnostics(f.path('lib/ext.dart')).where((d) => d.code == 'NG8001'), isEmpty);
  });

  test('editor buffers are analyzed incrementally', () {
    diagnose(appWith('<x-counter label="a"></x-counter>{{ title | shout }}'));
    f.edit(rel, appWith('<x-counter label="a"></x-counter>{{ title | shout }}{{ missing }}'));
    expect(f.service.getDiagnostics(f.path(rel)).map((d) => d.code), contains('NGX2339'));
    f.edit(rel, appWith('<x-counter label="a"></x-counter>{{ title | shout }}'));
    expect(f.service.getDiagnostics(f.path(rel)), isEmpty);
  });

  test('Sass errors and warnings report in the stylesheet (partials included), with ngx.json options', () {
    f.write('lib/_vars.scss', '\$a: 1px;\n.v {\n  width: \$missing;\n}\n');
    f.write('lib/styled.scss', "@use 'vars';\n@warn 'heads up';\n");
    f.write('lib/styled.dart', r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'styled-cmp', template: '-', styleUrl: 'styled.scss', styles: [r'.x { y: $z; }'])
class Styled {}
""");
    f.write('ngx.json', '{"inlineStyleLanguage": "scss"}');
    f.service.fileChangedOnDisk(f.path('ngx.json'));
    f.service.fileChangedOnDisk(f.path('lib/styled.dart'));
    expect(f.service.isAngularFile(f.path('lib/styled.scss')), isTrue);
    final partial = f.service.getDiagnostics(f.path('lib/_vars.scss'));
    expect(partial.single.message, 'Undefined variable.');
    expect(f.textAt('lib/_vars.scss', partial.single.range), r'$missing');
    expect(partial.single.severity, LsSeverity.error);
    // The inline style is compiled as SCSS (ngx.json) and its error is in the Dart file.
    final dart = f.service.getDiagnostics(f.path('lib/styled.dart'));
    expect(dart.map((d) => d.message), contains('Undefined variable.'));
  });

  test('Less errors report in the stylesheet (imported files included), with ngx.json options', () {
    f.write('lib/vars.less', '@a: 1px;\n.v {\n  width: @missing;\n}\n');
    f.write('lib/styled.less', "@import 'vars';\n");
    f.write('lib/styled.dart', r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'styled-cmp', template: '-', styleUrl: 'styled.less', styles: ['.x { y: @z; }'])
class Styled {}
""");
    f.write('ngx.json', '{"inlineStyleLanguage": "less"}');
    f.service.fileChangedOnDisk(f.path('ngx.json'));
    f.service.fileChangedOnDisk(f.path('lib/styled.dart'));
    expect(f.service.isAngularFile(f.path('lib/styled.less')), isTrue);
    final imported = f.service.getDiagnostics(f.path('lib/vars.less'));
    expect(imported.single.message, 'variable @missing is undefined');
    expect(f.service.getDiagnostics(f.path('lib/styled.less')), isEmpty);
    expect(imported.single.severity, LsSeverity.error);
    expect(f.service.getDiagnostics(f.path('lib/styled.dart')).map((d) => d.message),
        contains('variable @z is undefined'));
    // Fixed in an editor buffer, then on disk.
    f.edit('lib/vars.less', '@a: 1px;\n.v {\n  width: @a;\n}\n');
    expect(f.service.getDiagnostics(f.path('lib/vars.less')), isEmpty);
  });

  test('template type errors recorded by ngx check are shown while the file is unchanged', () async {
    f.write('lib/typed.dart', r'''
import 'package:ngx_next/core.dart';

@Component(selector: 'typed-cmp', template: '<button (click)="toggle(1)">{{ title.nope }}</button>')
class Typed {
  String title = '';
  void toggle() {}
}
''');
    final result =
        await runCheck(BuildOptions(root: Directory(f.path('')), printDiagnostics: false), checker: TypeChecker.cfe);
    // (The fixture's other files have template errors of their own.)
    expect(result.diagnostics.where((d) => d.file == 'lib/typed.dart'), hasLength(2),
        reason: result.diagnostics.join('\n'));
    f.service.fileChangedOnDisk(f.path('lib/typed.dart'));
    final diagnostics = f.service.getDiagnostics(f.path('lib/typed.dart'));
    expect([for (final d in diagnostics) f.textAt('lib/typed.dart', d.range)], unorderedEquals(['toggle(1)', 'nope']));
    expect(diagnostics.map((d) => d.code), everyElement('dart'));
    expect(diagnostics.map((d) => d.message), contains(matches("The getter 'nope' isn't defined for the (class|type) 'String'.")));
    // Not shown any more once the file changes (until the next check).
    f.edit('lib/typed.dart', '${f.texts['lib/typed.dart']}\n');
    expect(f.service.getDiagnostics(f.path('lib/typed.dart')), isEmpty);
  });

  group('host directives', () {
    String hosting(String hostDirectives, {String template = ''}) => '''
import 'package:ngx_next/core.dart';

@Directive()
class Dir {
  @Input('one')
  String first = '';
  @Input()
  String two = '';
  final changed = output<String>();
}

@Directive()
class RequiredDir {
  final must = input.required<String>();
}

@Component(selector: 'x-comp', template: '')
class Comp {}

@Directive(selector: '[a]', hostDirectives: [HostDirective(Dir, inputs: ['one: x'])])
class A {}

@Directive(selector: '[b]', hostDirectives: [HostDirective(Dir, inputs: ['one: y'])])
class B {}

String notADirective() => '';

@Component(
  selector: 'app-root',
  imports: [A, B],
  hostDirectives: [$hostDirectives],
  template: """$template<i a></i><i b></i>""",
)
class App {
  String title = '';
}
''';

    final invalid = {
      'notADirective': ('NG2013', 'must be a standalone directive'),
      'Comp': ('NG2015', 'Host directive Comp cannot be a component'),
      'App': ('NGX0005', 'circular'),
      "HostDirective(Dir, inputs: ['nope'])": ('NG2017', 'does not have an input with a public name of nope'),
      "HostDirective(Dir, outputs: ['nope'])": ('NG2017', 'does not have an output with a public name of nope'),
      "HostDirective(Dir, inputs: ['one: two'])": ('NG2018', 'Cannot alias input one of host directive Dir to two'),
      'RequiredDir': ('NG2019', "Required input 'must' from host directive RequiredDir must be exposed."),
    };
    invalid.forEach((source, expected) {
      test('$source (${expected.$1})', () {
        expect(only(diagnose(hosting(source)), expected.$1).message, contains(expected.$2));
      });
    });

    test('valid host directives have no diagnostics', () {
      expect(diagnose(hosting("HostDirective(Dir, inputs: ['one: alias', 'two'], outputs: ['changed'])")), isEmpty);
    });

    test('exposed inputs are known to the template, others are not (NG8002)', () {
      expect(diagnose(hosting('', template: '<b a [x]="title"></b>')), isEmpty);
      only(diagnose(hosting('', template: '<b a [two]="title"></b>')), 'NG8002');
    });

    test('conflicting exposed names (NG8024)', () {
      final d = only(diagnose(hosting('', template: '<b a b></b>')), 'NG8024');
      expect(d.message,
          contains('Input declared in Dir.first is exposed under the following conflicting names: "x", "y"'));
    });
  });
}
