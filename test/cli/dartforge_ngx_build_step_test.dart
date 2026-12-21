// The template step of `ngx serve --compiler dartforge`, with a fake
// generator process (fake_dartforge_ngx.dart) and a fake Dart builder.
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/paths.dart';
import 'package:ngx_next/src/cli/serve/build_step.dart';
import 'package:ngx_next/src/cli/serve/dartforge_ngx_build_step.dart';
import 'package:ngx_next/src/cli/serve/diagnostics.dart';
import 'package:test/test.dart';

import 'serve_test_utils.dart';

void main() {
  late Directory tmp;
  late String root;
  late FakeBuildStep dart;
  var dartStarted = 0;

  /// The path of [rel] (`/` separators) under the package.
  String at(String rel) => rel.split('/').fold(root, joinPath);

  setUp(() {
    tmp = Directory(Directory.systemTemp.createTempSync('ngx_dartforge_ngx').resolveSymbolicLinksSync());
    root = normalizePath(tmp.path);
    Directory(joinPath(root, 'lib')).createSync();
    File(at('lib/a.dart')).writeAsStringSync('// a\n');
    dart = FakeBuildStep();
    dartStarted = 0;
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void mode(String m) => File(joinPath(root, 'fake_ngx_mode')).writeAsStringSync(m);
  List<Object?> log() => [for (final l in File(joinPath(root, 'fake_ngx_log')).readAsLinesSync()) jsonDecode(l)];
  List<Map<String, Object?>> requests() => log().whereType<Map<String, Object?>>().toList();

  DartForgeNgxBuildStep step({List<String> configurations = const []}) {
    final s = DartForgeNgxBuildStep(
      executable: Platform.resolvedExecutable,
      leadingArguments: [File('test/cli/fake_dartforge_ngx.dart').absolute.path],
      root: root,
      configurations: configurations,
      fallback: () async {
        dartStarted++;
        return dart;
      },
    );
    addTearDown(s.dispose);
    return s;
  }

  test('the generator writes the files and reports the warnings', () async {
    mode('ok');
    final s = step(configurations: ['development']);
    final first = await s.build();
    expect(first.changedOutputs, {at('lib/a.ngx.dart')});
    expect(first.diagnostics.single.severity, Severity.warning);
    expect(first.diagnostics.single.code, 'NG8113');
    // The file of a diagnostic is relative to the root, with `/` separators.
    expect(first.diagnostics.single.file, 'lib/a.dart');
    expect(first.onlyViewsChanged, isFalse);
    expect(log().first, containsAllInOrder(['ngx', root, '--protocol', '--partial', '--sass', '--no-global-styles', '-c', 'development']));

    File(at('lib/a.html')).writeAsStringSync('<p></p>');
    final second = await s.build(changedPaths: {at('lib/a.html')});
    expect(second.onlyViewsChanged, isTrue);
    final sent = requests();
    // The first request asks for everything; the next one names the change.
    expect(sent[0], {'t': 'compile', 'id': 1, 'warnings': true});
    expect(sent[1]['changed'], [at('lib/a.html')]);
    expect(sent[1]['removed'], isEmpty);
    expect(dartStarted, 0);
  });

  test('a generator without warnings is not asked for them', () async {
    mode('old');
    final result = await step().build();
    expect(result.diagnostics, isEmpty);
    expect(requests().single, {'t': 'compile', 'id': 1});
  });

  test('the libraries the generator refuses are built by ngx build', () async {
    mode('refused');
    dart.next = BuildStepResult(changedOutputs: {at('lib/b.ngx.dart')}, summary: 'ngx: 1 written');
    final result = await step().build();
    expect(dart.calls.single, {at('lib/b.dart')});
    expect(result.changedOutputs, {at('lib/a.ngx.dart'), at('lib/b.ngx.dart')});
    expect(result.summary, contains('ngx build: 1 refused library'));
  });

  test('without a generator, ngx build does everything, and says why', () async {
    mode('missing');
    final s = step();
    final first = await s.build();
    expect(first.diagnostics.first.message, contains('no template generator'));
    expect(first.diagnostics.first.message, contains('unknown command'));
    await s.build(changedPaths: {at('lib/a.dart')});
    expect(dart.calls, [null, {at('lib/a.dart')}]);
    // Not tried again.
    expect(log().whereType<List<Object?>>(), hasLength(1));
  });

  test('a generator of another protocol is not used', () async {
    mode('protocol');
    final result = await step().build();
    expect(result.diagnostics.first.message, contains('speaks "dfdev/9"'));
    expect(dart.calls, [null]);
  });

  test('a generator that exits is restarted on the next change', () async {
    mode('crash');
    final s = step();
    await s.build();
    final second = await s.build(changedPaths: {at('lib/a.dart')});
    expect(second.diagnostics.first.message, contains('this time'));
    expect(second.diagnostics.first.message, contains('exited with code 101'));
    expect(dart.calls, [null]);
    mode('ok');
    final third = await s.build(changedPaths: {at('lib/a.dart')});
    expect(third.changedOutputs, {at('lib/a.ngx.dart')});
    // The new process reads everything.
    expect(requests().last, {'t': 'compile', 'id': 1, 'warnings': true});
  });
}
