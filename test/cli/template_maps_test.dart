// Template maps (`.dart_tool/ngx/template_maps`): written by `ngx build`,
// used to report the Dart type checker's diagnostics in generated code at the
// template, by `ngx serve` and `ngx check`.
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/check.dart';
import 'package:ngx_next/src/cli/serve/dev_server.dart';
import 'package:ngx_next/src/cli/serve/diagnostics.dart';
import 'package:ngx_next/src/cli/template_maps.dart';
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';
import 'serve_test_utils.dart';

/// The components of the error matrix (benchmark/angulardart/error_matrix.dart):
/// one type error of each kind in a template.
const String source = r'''
import 'package:ngx_next/core.dart';

class Item {
  Item(this.id, this.name);
  final int id;
  final String name;
}

@Pipe('cut')
class CutPipe {
  String transform(String value, int length) => value;
}

@Component(selector: 'child-cmp', template: '<p>{{ title }}</p>')
class ChildCmp {
  @Input()
  String title = '';
  final picked = output<Item>();
}

@Component(
  selector: 'app-cmp',
  imports: [ChildCmp, CutPipe],
  template: """
<child-cmp [title]="42" (picked)="search(\$event)"></child-cmp>
<button (click)="toggle(1)">{{ missing() }}</button>
<p>{{ name() - 1 }} {{ name() | cut:'x' }} {{ list().nativeElement }}</p>
@for (item of items; track item.id) { <i>{{ item.nope }}</i> }
""",
)
class AppCmp {
  final name = signal('n');
  final items = <Item>[];
  final list = viewChild<ElementRef<Object>>('list');
  void search(String value) {}
  void toggle() {}
}
''';

/// `line:column` (1-based) of [needle] in [text] (+ [delta]).
String at(String text, String needle, {int delta = 0}) {
  final i = text.indexOf(needle);
  expect(i, greaterThanOrEqualTo(0), reason: '"$needle" not found');
  final before = text.substring(0, i + delta);
  return '${'\n'.allMatches(before).length + 1}:${i + delta - before.lastIndexOf('\n')}';
}

void main() {
  late Directory dir;
  late String root;
  setUp(() {
    dir = setUpPackage({'lib/app.dart': source, 'web/main.dart': 'void main() {}\n'});
    root = dir.resolveSymbolicLinksSync();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String generated() => File('$root/lib/app.ngx.dart').readAsStringSync();

  /// A CFE diagnostic at [needle] in the generated library.
  Diagnostic dartError(String needle, {int delta = 0, String message = 'Some type error.'}) {
    final loc = at(generated(), needle, delta: delta).split(':');
    return parseCfeDiagnostics('lib/app.ngx.dart:${loc[0]}:${loc[1]}: Error: $message\n  code\n  ^^^^\n',
            source: 'ddc', root: root)
        .single;
  }

  test('the build writes, keeps and removes the maps', () {
    Builder(BuildOptions(root: Directory(root), printDiagnostics: false)).build();
    final map = File('$root/$templateMapsDir/lib/app.ngx.dart.map');
    expect(map.existsSync(), isTrue);
    expect(utf8.decode(map.readAsBytesSync(), allowMalformed: true), isNot(contains(root)),
        reason: 'template paths are relative to the root');

    // A deleted map is written again by the next (cached) build.
    map.deleteSync();
    Builder(BuildOptions(root: Directory(root), printDiagnostics: false)).build();
    expect(map.existsSync(), isTrue);

    // A source without components loses both.
    File('$root/lib/app.dart').writeAsStringSync('int x = 1;\n');
    Builder(BuildOptions(root: Directory(root), printDiagnostics: false)).build();
    expect(File('$root/lib/app.ngx.dart').existsSync(), isFalse);
    expect(map.existsSync(), isFalse);
  });

  test('diagnostics in generated code are reported at the template', () {
    Builder(BuildOptions(root: Directory(root), printDiagnostics: false)).build();
    final mapper = TemplateDiagnosticMapper(root);
    final d = mapper.map(dartError(r'ctx.search($event)', delta: 'ctx.search('.length,
        message: "The argument type 'Item' can't be assigned to the parameter type 'String'."));
    expect(d.location, 'lib/app.dart:${at(source, r'\$event)"')}');
    expect(d.message, "The argument type 'Item' can't be assigned to the parameter type 'String'.");
    expect(d.source, 'ddc');
    expect(
        d.context.split('\n'),
        containsAllInOrder([
          r'<child-cmp [title]="42" (picked)="search(\$event)"></child-cmp>',
          '${' ' * (r'<child-cmp [title]="42" (picked)="search('.length)}${'^' * r'\$event'.length}',
          'Error occurs in the template of component AppCmp lib/app.dart:${at(source, 'AppCmp {')}.',
          startsWith('Reported by ddc in the generated code at lib/app.ngx.dart:'),
        ]));
    // Not in generated code, or outside of any template span: unchanged.
    final other = Diagnostic(source: 'ddc', severity: Severity.error, message: 'x', file: 'lib/app.dart', line: 1, column: 1);
    expect(identical(mapper.map(other), other), isTrue);
    final def = dartError('AppCmpNgDef');
    expect(identical(mapper.map(def), def), isTrue);
  });

  test('a stale map is not used', () {
    Builder(BuildOptions(root: Directory(root), printDiagnostics: false)).build();
    final d = dartError('ctx.toggle(1)');
    File('$root/lib/app.ngx.dart').writeAsStringSync('${generated()}\n// edited\n');
    final m = TemplateDiagnosticMapper(root).map(d);
    expect(m.file, 'lib/app.ngx.dart');
  });

  test('errors of the template compiler win over the Dart errors they cause', () {
    Builder(BuildOptions(root: Directory(root), printDiagnostics: false)).build();
    final d = dartError('ctx.toggle(1)');
    final line = at(source, 'toggle(1)').split(':').first;
    final ngx = Diagnostic(
        source: 'ngx', severity: Severity.error, message: 'parse error', file: 'lib/app.dart', line: int.parse(line), column: 1);
    expect(TemplateDiagnosticMapper(root).mapAll([d], templateErrors: [ngx]), isEmpty);
    expect(TemplateDiagnosticMapper(root).mapAll([d]).single.file, 'lib/app.dart');
  });

  test('ngx serve reports the web compiler errors at the template', () async {
    Builder(BuildOptions(root: Directory(root), printDiagnostics: false)).build();
    final compiler = FakeCompiler();
    final server = DevServer(
      config: ServeConfig(root: root, webDir: '$root/web', entry: '$root/web/main.dart', host: '127.0.0.1', port: 0),
      buildStep: FakeBuildStep(),
      compiler: compiler,
      logger: const ServeLogger(quiet: true),
      watch: false,
    );
    addTearDown(server.close);
    await server.start();
    compiler.nextDiagnostics = [dartError('ctx.toggle(1)', delta: 'ctx.toggle'.length)];
    await server.onChanges({'$root/lib/app.dart'});
    expect(server.diagnostics.single.location, 'lib/app.dart:${at(source, 'toggle(1)')}');
  });

  test('ngx check reports the template compiler errors, multi-line messages included', () async {
    File('$root/lib/app.dart').writeAsStringSync(source.replaceFirst('<p>{{ name() - 1 }}', '<app-missing></app-missing><p>'));
    final result = await runCheck(BuildOptions(root: Directory(root), printDiagnostics: false), checker: TypeChecker.cfe);
    final ng = result.diagnostics.where((d) => d.code == 'NG8001').single;
    expect(ng.location, 'lib/app.dart:${at(File('$root/lib/app.dart').readAsStringSync(), '<app-missing>')}');
    expect(ng.message, "'app-missing' is not a known element:");
    expect(ng.context, contains("1. If 'app-missing' is an Angular component"));
    expect(result.exitCode, 1);
  });

  // The type errors of the error matrix, found by the Dart SDK.
  for (final checker in TypeChecker.values) {
    test('ngx check (${checker.name}) reports template type errors at the template', () async {
      final result = await runCheck(BuildOptions(root: Directory(root), printDiagnostics: false), checker: checker);
      final byLocation = {for (final d in result.diagnostics) d.location: d.message};
      printOnFailure(result.diagnostics.map((d) => d.format()).join('\n'));
      String loc(String needle, {int delta = 0}) => 'lib/app.dart:${at(source, needle, delta: delta)}';
      // `ngx check` names its tool in the context, the message is the tool's.
      expect(byLocation.keys, everyElement(startsWith('lib/app.dart:')), reason: '$byLocation');
      // Wrong input type: at the binding (analyzer: the value).
      expect(byLocation.keys, anyOf(contains(loc('[title]="42"')), contains(loc('42"'))));
      // Wrong `$event` type: at `$event`.
      expect(byLocation[loc(r'\$event)"')], contains("'Item'"));
      // Wrong argument count: at the call or the extra argument.
      expect(byLocation.keys, anyOf(contains(loc('toggle(1)')), contains(loc('1)"'))));
      // Unknown member: at its name, from the template compiler (NGX2339). It
      // does not hide the other error of its line, the argument count.
      expect(byLocation[loc('missing()')], contains("'missing'"));
      // Wrong operand type: at the operator expression.
      expect(byLocation.keys, anyOf(contains(loc('name() - 1')), contains(loc('1 }}'))));
      // Wrong pipe argument type: at the argument.
      expect(byLocation[loc("'x' }}")], contains("'String'"));
      // Access through a nullable value: at the member.
      expect(byLocation[loc('nativeElement')], contains('nativeElement'));
      // Unknown member of a `@for` item: at its name.
      expect(byLocation[loc('nope }}')], contains("'nope'"));
      expect(result.diagnostics, hasLength(8));
      // Only the messages: not frontend_server's protocol (sources, keys).
      expect(result.diagnostics.map((d) => d.context), everyElement(isNot(contains('file://'))));
      expect(result.exitCode, 1);
    });
  }

  test('ngx watch --check reports the template type errors after each build', () async {
    final options = BuildOptions(root: Directory(root), printDiagnostics: false);
    final builder = Builder(options);
    final checker = ResidentChecker(options);
    addTearDown(checker.close);
    void write(String path, String text) => File('$root/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    Future<List<String>> change(Map<String, String> files) async {
      files.forEach(write);
      final changed = {for (final f in files.keys) '$root/$f'};
      final result = await checker.check(builder.build(changedPaths: changed), changed);
      printOnFailure(result.diagnostics.map((d) => d.format()).join('\n'));
      return [for (final d in result.diagnostics) d.location];
    }

    // `missing()` is an error of the build, not of the check.
    final build = builder.build();
    expect(build.diagnostics.map((d) => d.code), ['NGX2339']);
    final first = await checker.check(build);
    expect(first.diagnostics, hasLength(7));
    expect(first.exitCode, 1);
    expect(first.diagnostics.map((d) => d.location), everyElement(startsWith('lib/app.dart:')));

    // An error less; the others are still there.
    final fixed = source.replaceFirst('missing()', 'name()').replaceFirst('toggle(1)', 'toggle()');
    expect(await change({'lib/app.dart': fixed}), hasLength(6));

    // A new library, with an error: those of the other one stay.
    String other(String expression) => """
import 'package:ngx_next/core.dart';

@Component(selector: 'other-cmp', template: '<p>{{ $expression }}</p>')
class OtherCmp {
  final name = 'n';
}
""";
    final both = await change({'lib/other.dart': other('name.nope')});
    expect(both.where((l) => l.startsWith('lib/app.dart:')), hasLength(6));
    expect(both.where((l) => l.startsWith('lib/other.dart:')).single,
        'lib/other.dart:${at(other('name.nope'), 'nope')}');

    // Without errors, then one again.
    final clean = source.replaceFirst(RegExp(r'template: """[\s\S]*?"""'), 'template: ""');
    expect(await change({'lib/app.dart': clean}), hasLength(1));
    expect(await change({'lib/other.dart': other('name.length')}), isEmpty);
    expect(await change({'lib/other.dart': other('name.nope')}), hasLength(1));

    // A removed library.
    File('$root/lib/other.dart').deleteSync();
    final removed = {'$root/lib/other.dart'};
    expect((await checker.check(builder.build(changedPaths: removed), removed)).diagnostics, isEmpty);
  });
}
