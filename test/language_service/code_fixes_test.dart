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
    });
  });

  tearDown(() => f.dispose());

  String appWith(String template, {String imports = 'Counter, ShoutPipe', String members = ''}) => """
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
$members}
""";

  /// The code actions for the single diagnostic with [code] of [source].
  List<LsCodeAction> actionsFor(String source, String code) {
    f.write(rel, source);
    f.service.fileChangedOnDisk(f.path(rel));
    final ds = f.service.getDiagnostics(f.path(rel)).where((d) => d.code == code).toList();
    expect(ds, hasLength(1), reason: 'expected one $code diagnostic');
    return f.service.getCodeActions(f.path(rel), ds.single.range, [code]);
  }

  /// Applies the edits of [action] to [rel] and returns the new text.
  String apply(LsCodeAction action, [String file = rel]) =>
      applyEdits(f.texts[file]!, action.edits.where((e) => e.path == f.path(file)).toList());

  test('banana in box', () {
    final actions = actionsFor(appWith('<x-counter label="a" ([count])="count"></x-counter>{{ title | shout }}'), 'NG8101');
    expect(actions.map((a) => a.title), ["fix invalid banana-in-box for '([count])=\"count\"'"]);
    expect(actions.single.kind, 'quickfix');
    expect(apply(actions.single), contains('<x-counter label="a" [(count)]="count">'));
  });

  test('missing required input', () {
    final actions = actionsFor(appWith('<x-counter></x-counter>{{ title | shout }}'), 'NG8008');
    expect(actions.map((a) => a.title), ['Create [label]="" attribute for "x-counter"']);
    final out = apply(actions.single);
    expect(out, contains('<x-counter [label]=""></x-counter>'));
  });

  test('missing import of a component from another library', () {
    final actions = actionsFor(appWith('<x-badge></x-badge>{{ title | shout }}', imports: 'ShoutPipe'), 'NG8001');
    expect(actions.map((a) => a.title), ["Import Badge from 'other.dart' on App"]);
    final out = apply(actions.single);
    expect(out, contains("import 'widgets.dart';\nimport 'other.dart';"));
    expect(out, contains('imports: [ShoutPipe, Badge],'));
  });

  test('missing import of a pipe in the same import graph', () {
    final actions = actionsFor(appWith('<x-counter label="a"></x-counter>{{ title | lower }}', imports: 'Counter'), 'NG8004');
    expect(actions.map((a) => a.title), ["Import LowerPipe from 'other.dart' on App"]);
    expect(apply(actions.single), contains('imports: [Counter, LowerPipe],'));
  });

  test('missing import of a library-local directive needs no Dart import', () {
    final actions = actionsFor(appWith('<x-counter label="a"></x-counter>{{ title | shout }}', imports: 'ShoutPipe'), 'NG8001');
    expect(actions.map((a) => a.title), ['Import Counter']);
    final out = apply(actions.single);
    expect(out, contains('imports: [ShoutPipe, Counter],'));
    expect(RegExp("import 'widgets.dart';").allMatches(out), hasLength(1));
  });

  test('unused imports', () {
    final one = actionsFor(appWith('{{ title | shout }}'), 'NG8113');
    expect(one.map((a) => a.title), ['Remove unused import Counter']);
    expect(apply(one.single), contains('imports: [ShoutPipe],'));
    final all = actionsFor(appWith('<p></p>'), 'NG8113');
    expect(all.map((a) => a.title), ['Remove all unused imports']);
    expect(apply(all.single), contains('imports: [],'));
  });

  test('missing member: method with typed parameters', () {
    final actions = actionsFor(appWith('<x-counter label="a"></x-counter>{{ title | shout }}<button (click)="save(title, 1)"></button>'), 'NGX2339');
    expect(actions.map((a) => a.title), ["Declare method 'save'"]);
    expect(apply(actions.single), contains('  void save(String arg0, int arg1) {\n    throw UnimplementedError();\n  }\n}'));
  });

  test('missing member: property typed from an assignment', () {
    final actions = actionsFor(appWith('<x-counter label="a"></x-counter>{{ title | shout }}<button (click)="flag = true"></button>'), 'NGX2339');
    expect(actions.map((a) => a.title), ["Declare property 'flag'"]);
    expect(apply(actions.single), contains('  bool flag;\n}'));
  });

  test('codes filter the fixes', () {
    f.write(rel, appWith('<x-counter></x-counter>{{ title | shout }}'));
    final d = f.service.getDiagnostics(f.path(rel)).single;
    expect(f.service.getCodeActions(f.path(rel), d.range, ['NG8001']), isEmpty);
    expect(f.service.getCodeActions(f.path(rel), d.range, const []), isNotEmpty);
  });

  group('convert @Input() to signal input', () {
    const widgetsRel = 'lib/widgets.dart';

    LsCodeAction? refactor(String needle) {
      f.write(rel, appWith('<x-counter label="a" [note]="title"></x-counter>{{ title | shout }}'));
      final pos = f.at(widgetsRel, needle);
      final actions = f.service
          .getCodeActions(f.path(widgetsRel), LsRange(pos, pos), const [])
          .where((a) => a.kind == 'refactor.rewrite');
      return actions.firstOrNull;
    }

    test('offered on a plain @Input field', () {
      final action = refactor('note;')!;
      expect(action.title, 'Convert @Input() note to signal input');
      final out = apply(action, widgetsRel);
      expect(out, contains('final note = input<String?>(null);'));
      expect(out, isNot(contains('@Input()\n  String? note;')));
    });

    test('rewrites reads in templates', () {
      f.write('lib/reader.dart', """
import 'package:ngx_next/core.dart';

import 'widgets.dart';

@Component(selector: 'x-reader', imports: [Counter], template: '<x-counter #c label="b"></x-counter>{{ c.note }}')
class Reader {}
""");
      final action = refactor('note;')!;
      final out = applyEdits(f.texts['lib/reader.dart']!, action.edits.where((e) => e.path == f.path('lib/reader.dart')).toList());
      expect(out, contains('{{ c.note() }}'));
    });

    test('rewrites reads in strings', () {
      f.edit(widgetsRel, r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'x-counter', template: '')
class Counter {
  @Input() String note = '';
  String get text => 'a $note ${note.length}';
}
""");
      final pos = f.at(widgetsRel, 'note =');
      final action = f.service
          .getCodeActions(f.path(widgetsRel), LsRange(pos, pos), const [])
          .singleWhere((a) => a.kind == 'refactor.rewrite');
      final out = apply(action, widgetsRel);
      expect(out, contains("final note = input<String>('');"));
      expect(out, contains(r"'a ${note()} ${note().length}'"));
    });

    test('not offered on setters', () {
      expect(refactor('xUnless(bool'), isNull);
    });
  });
}
