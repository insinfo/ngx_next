// End-to-end: `@defer` blocks compiled by the ngx builder, rendered on the
// server (placeholders only) and with browser semantics over the server DOM
// (triggers recorded and fired by the fixture). Dependencies only `@defer`
// blocks use are imported `deferred as` and split by dart2js.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  late List<String> out;

  setUpAll(() async {
    dir = setUpFixture('fixture_defer');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) {
      final gen = File('${dir.path}/lib/app.ngx.dart');
      fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}\n${gen.existsSync() ? gen.readAsStringSync() : ''}');
    }
    out = (run.stdout as String).replaceAll('\r\n', '\n').split('---\n');
  });

  /// The lines printed after the document.
  List<String> lines(String stage) => stage.substring(stage.lastIndexOf('</body>') + 7).trim().split('\n');

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  test('server renders placeholders and fires no trigger', () {
    final html = out[0];
    expect(html, contains('<section id="idle"><i>p-idle</i></section>'));
    // `on immediate` without @loading renders the placeholder first.
    expect(html, contains('<section id="imm"><i>p-imm</i></section>'));
    expect(html, contains('<section id="when"><i>p-when</i></section>'));
    expect(html, contains('<section id="hover"><i>p-hover</i></section>'));
    expect(html, contains('<section id="inter"><b>p-inter</b></section>'));
    expect(html, contains('<section id="timer"><i>p-timer</i></section>'));
    // No placeholder: nothing until the block loads.
    expect(html, contains('<section id="for"></section>'));
    expect(html, contains('<section id="nested"><i>p-nested</i></section>'));
    expect(html, isNot(contains('heavy')));
    expect(html, contains('<section id="chart"><i>p-chart</i></section><shared-badge><i>shared-badge-marker</i></shared-badge>'));
    expect(html, contains('<section id="gauge"><i>p-gauge</i></section>'));
    // No dependency function ran.
    expect(html, endsWith('loads=0\n'));
  });

  group('code splitting', () {
    String generated() => File('${dir.path}/lib/app.ngx.dart').readAsStringSync();

    test('dependencies only used by @defer blocks are imported deferred', () {
      final code = generated();
      expect(code, contains("import 'package:fixture/charts.ngx.dart' deferred as _ngxd0;"));
      expect(code, contains('dependencyResolverFn: () => [_ngxd0.loadLibrary().then((_) => _ngxd0.ngxInit())]'));
      expect(code, contains('_ngxd0.LazyChartNgDef'));
      expect(code, contains('_ngxd0.ShoutPipeNgPipe'));
      // Only one block loads them, another one the gauge's library.
      expect(RegExp(r'dependencyResolverFn: \(\) => \[_ngxd0\.').allMatches(code), hasLength(1));
      expect(code, contains("import 'package:fixture/gauge.ngx.dart' deferred as _ngxd1;"));
      expect(code, contains('dependencyResolverFn: () => [_ngxd1.loadLibrary().then((_) => _ngxd1.ngxInit())]'));
      // The library's injectables register when it loads, not at startup.
      final init = code.substring(code.indexOf('void ngxInit()'));
      expect(init, isNot(contains('_ngxd0')));
    });

    test('an import also used eagerly, or by the code of the library, stays eager', () {
      final code = generated();
      // shared.dart: `SharedBadge` is used outside of the block, and
      // `sharedVersion` by the component class, so `OtherWidget` (only used
      // by the block) is not deferred either.
      expect(code, isNot(contains("shared.ngx.dart' deferred")));
      expect(code, isNot(matches(RegExp(r'_ngxd\d+\.(SharedBadge|OtherWidget)'))));
      // Same library.
      expect(code, isNot(matches(RegExp(r'_ngxd\d+\.Heavy'))));
    });

    test('the browser side compiles with dart2js into a part file loaded by the block', () async {
      final out = '${dir.path}/build/main.dart.js';
      final run = await Process.run(
          Platform.resolvedExecutable, ['compile', 'js', '-O1', '--no-source-maps', '-o', out, 'web/main.dart'],
          workingDirectory: dir.path);
      expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
      final main = File(out).readAsStringSync();
      // One part file per deferred library.
      final parts = [
        for (final f in Directory('${dir.path}/build').listSync())
          if (f is File && f.path.endsWith('.part.js')) f.readAsStringSync(),
      ];
      expect(parts, hasLength(2));
      final deferred = parts.singleWhere((p) => p.contains('lazy-chart-marker'));
      final gauge = parts.singleWhere((p) => p.contains('lazy-gauge-marker'));
      // The component's template, view and class, its injectable and pipe.
      expect(deferred, contains('ChartData'));
      expect(deferred, isNot(contains('lazy-gauge-marker')));
      expect(gauge, isNot(contains('lazy-chart-marker')));
      expect(main, isNot(contains('lazy-chart-marker')));
      expect(main, isNot(contains('lazy-gauge-marker')));
      expect(main, isNot(contains('_LazyChartView')));
      // Eager dependencies stay in the main output.
      expect(main, contains('shared-badge-marker'));
      expect(main, contains('other-widget-marker'));
      expect(deferred, isNot(contains('shared-badge-marker')));
      expect(deferred, isNot(contains('other-widget-marker')));
    });
  });

  test('browser: immediate blocks load, others wait for their triggers', () {
    final html = out[1];
    expect(html, contains('<section id="imm"><heavy-cmp label="imm">heavy imm</heavy-cmp></section>'));
    expect(html, contains('<section id="for"><heavy-cmp>heavy a</heavy-cmp><heavy-cmp>heavy b</heavy-cmp></section>'));
    expect(html, contains('<section id="idle"><i>p-idle</i></section>'));
    expect(html, contains('<section id="when"><i>p-when</i></section>'));
    expect(html, contains('<section id="hover"><i>p-hover</i></section>'));
    expect(html, contains('<section id="chart"><i>p-chart</i></section>'));
    // `prefetch on immediate` loaded the gauge's library; the block waits
    // for its main trigger.
    expect(html, contains('<section id="gauge"><i>p-gauge</i></section>'));
    expect(lines(html).last, 'loads=1');
    // Trigger elements: the referenced button, the placeholder's root
    // element and an element of the parent view.
    final triggers = lines(html)[0];
    expect(triggers, contains('hover:button'));
    expect(triggers, contains('interaction:b'));
    expect(triggers, contains('viewport:p'));
    // `on idle` (default) and `prefetch on idle`.
    expect(triggers, contains('idle=2'));
  });

  test('browser: fired triggers render the main content', () {
    final html = out[2];
    expect(html, contains('<section id="idle"><heavy-cmp label="idle">heavy idle</heavy-cmp></section>'));
    expect(html, contains('<section id="when"><heavy-cmp label="when">heavy when</heavy-cmp></section>'));
    expect(html, contains('<section id="hover"><heavy-cmp label="hover">heavy hover</heavy-cmp></section>'));
    expect(html, contains('<section id="inter"><heavy-cmp label="inter">heavy inter</heavy-cmp></section>'));
    expect(html, contains('<section id="nested"> nested </section>'));
    expect(html, contains('<section id="gauge"><lazy-gauge><u>lazy-gauge-marker</u></lazy-gauge></section>'));
    // Triggered blocks removed their triggers.
    expect(lines(html)[0], 'idle=0');
    // Stability holds until the tick checking content rendered once the
    // dependencies loaded.
    expect(html, contains('<lazy-chart><b class="chart">lazy-chart-marker DATA!</b></lazy-chart> PIPE! '));
    // The chart's block loaded its library; the gauge's was already loaded.
    expect(lines(html)[1], 'loads=2');
  });

  test('trigger target diagnostics', () {
    final bad = File('${dir.path}/lib/bad.dart')
      ..writeAsStringSync(r"""
import 'package:ngx_next/core.dart';

@Component(
  selector: 'bad-cmp',
  template: '''
@defer (on hover) { a }
@defer (on interaction) { b } @placeholder { <i>1</i><i>2</i> }
@defer (on viewport(missing)) { c }
@if (true) { <span #inner></span> }
@defer (on hover(inner)) { d }
@defer (on hover(late)) { e } <b #late></b>
''',
)
class Bad {}
""");
    try {
      final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
      final messages = {for (final d in stats.diagnostics) '${d.code}: ${d.message}'};
      expect(messages, contains('NG8019: Trigger with no target can only be placed on an @defer that has a @placeholder block'));
      expect(
          messages,
          contains('NG8020: Trigger with no target can only be placed on an @defer that has a @placeholder block '
              'with exactly one root element node'));
      expect(
          messages,
          contains('NG8010: Trigger cannot find reference "missing".\nCheck that an element with #missing exists in '
              "the same template and it's accessible from the @defer block.\nDeferred blocks can only access "
              'triggers in same view, a parent embedded view or the root view of the @placeholder block.'));
      // A reference in a child view is not accessible; one declared later in
      // the same view is.
      expect(messages.where((m) => m.contains('"inner"')), hasLength(1));
      expect(messages.where((m) => m.contains('"late"')), isEmpty);
      expect(stats.errors, 4);
    } finally {
      bad.deleteSync();
      final generated = File('${dir.path}/lib/bad.ngx.dart');
      if (generated.existsSync()) generated.deleteSync();
    }
  });

  test('browser: timer trigger with loading `after` never shows @loading', () {
    final html = out[3];
    expect(html, contains('<section id="timer"> done </section>'));
    expect(html, isNot(contains('l-timer')));
  });

  test('browser: a block with deferred dependencies renders them once loaded', () {
    // The VM throws on any access to a deferred library before its
    // `loadLibrary()` completes: rendering proves the block loaded it.
    final html = out[3];
    expect(
        html,
        contains('<section id="chart"><lazy-chart><b class="chart">lazy-chart-marker DATA!</b></lazy-chart> PIPE! '
            '<shared-badge><i>shared-badge-marker</i></shared-badge>'
            '<other-widget><i>other-widget-marker</i></other-widget></section>'));
  });
}
