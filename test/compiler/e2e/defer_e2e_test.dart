// End-to-end: `@defer` blocks compiled by the ngx builder, rendered on the
// server (placeholders only) and with browser semantics over the server DOM
// (triggers recorded and fired by the fixture).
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
  });

  test('browser: immediate blocks load, others wait for their triggers', () {
    final html = out[1];
    expect(html, contains('<section id="imm"><heavy-cmp label="imm">heavy imm</heavy-cmp></section>'));
    expect(html, contains('<section id="for"><heavy-cmp>heavy a</heavy-cmp><heavy-cmp>heavy b</heavy-cmp></section>'));
    expect(html, contains('<section id="idle"><i>p-idle</i></section>'));
    expect(html, contains('<section id="when"><i>p-when</i></section>'));
    expect(html, contains('<section id="hover"><i>p-hover</i></section>'));
    // Trigger elements: the referenced button, the placeholder's root
    // element and an element of the parent view.
    final triggers = html.substring(html.lastIndexOf('</body>') + 7).trim();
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
    // Triggered blocks removed their triggers.
    final triggers = html.substring(html.lastIndexOf('</body>') + 7).trim();
    expect(triggers, 'idle=0');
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
}
