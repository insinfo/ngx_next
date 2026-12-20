// End-to-end: hydration of components using i18n blocks, with
// `withI18nSupport()` (the `i18n` group of
// platform-server/test/full_app_hydration_spec.ts, and updates after
// hydration). See `fixture_i18n_hydration`.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  final results = <String, Map<String, Object?>>{};

  setUpAll(() async {
    dir = setUpFixture('fixture_i18n_hydration');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}');
    for (final line in const LineSplitter().convert(run.stdout as String)) {
      if (!line.startsWith('RESULT ')) continue;
      final result = jsonDecode(line.substring(7)) as Map<String, Object?>;
      results[result['name']! as String] = result;
    }
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  Map<String, Object?> result(String name) {
    final r = results[name]!;
    expect(r['error'], isNull);
    return r;
  }

  /// Every node of the server is reused, and the content is [content].
  void hydrates(String name, String content) {
    final r = result(name);
    expect(r['annotated'], isTrue, reason: '${r['serverHtml']}');
    expect(r['skipped'], isFalse);
    expect(r['server'], content);
    expect(r['client'], content);
    expect(r['fresh'], isEmpty, reason: '${r['serverHtml']}\n${r['clientHtml']}');
  }

  test('components using i18n blocks are skipped without withI18nSupport()', () {
    final r = result('without support');
    expect(r['annotated'], isFalse);
    expect(r['skipped'], isTrue);
    expect(r['client'], '<div>Hi!</div>');
    expect(r['fresh'], ['<div>', '"Hi!"']);
  });

  const cases = {
    'simple': '<div>Hi!</div>',
    'embedded view': '<main><div>Hi!</div></main>',
    'ng-container': 'Hi!',
    'structural ng-container': 'Hi!',
    // Translations that do not include every placeholder.
    'dropped placeholder': '<div>Some normal content</div>',
    'projected': '<div><app-content><span>two</span><div>one</div></app-content></div>',
    'not projected': "<app-content>Content outside of 'if'.</app-content>",
    'interleaved': '<app-content>Start <div>Div</div> Middle <span>Span</span> End</app-content>',
    'disjoint': '<app-content>Start  Inner Start  Hello <span>World</span>! Inner End  Middle '
        '<span>Span</span> End</app-content>',
    'nested projection': '<app-content-outer><app-content>Start  Outer Start <span>Span</span> '
        'Hello <span>World</span>! Outer End  Middle  End</app-content></app-content-outer>',
    'hosting projected': '<div><app-content><span>Start Middle End</span></app-content></div>',
    'multiple elements': '<app-content> Start <span>Middle</span> End </app-content>',
    'disconnected by projection': '<app-content>Start <span>Middle</span> End</app-content>',
    'container anchor': '<div><div>one</div><dynamic-cmp>DynamicComponent content</dynamic-cmp><span>two</span></div>',
    'reordered': '<div><span>dos</span><div>uno</div></div>',
    'additional elements': '<div>Some <strong>strong</strong> content</div>',
    'removed elements': '<div>Bonjour!</div>',
    'simple ICUs': '<div>0 items, 1 item</div>',
    'nested ICUs': '<nested-cmp first="1" second="1"><div>one-one</div></nested-cmp>'
        '<nested-cmp first="1" second="2"><div>one-two</div></nested-cmp>'
        '<nested-cmp first="2" second="1"><div>two-<b>one</b>!</div></nested-cmp>'
        '<nested-cmp first="2" second="2"><div>two-<b>two</b>!</div></nested-cmp>'
        '<nested-cmp first="2" second="3"><div>two-<b></b>!</div></nested-cmp>',
    'shared data': '<count-cmp><div>21 items</div></count-cmp><count-cmp><div>19 items</div></count-cmp>'
        '<count-cmp><div>one item</div></count-cmp>',
    'containers': ' Container #1  Container #2 ',
    'ngFor': '<ol><li>1</li><li>2</li><li>3</li></ol>',
    '@for': '<ol><li>1</li><li>2</li><li>3</li></ol>',
    'live': '<b title="t1">one</b>A<ul><li>first</li><li>row 2</li><li>row 3</li></ul><p><em>x</em></p>',
  };
  cases.forEach((name, content) => test('hydrates: $name', () => hydrates(name, content)));

  test('an ICU whose case differs from the server is rendered again', () {
    final r = result('different case');
    expect(r['annotated'], isTrue);
    expect(r['server'], '<div>This is a <b>SERVER-ONLY</b> content</div>');
    expect(r['client'], '<div>This is a CLIENT-ONLY content</div>');
    expect(r['fresh'], ['"This is a CLIENT-ONLY content"']);
  });

  test('ngSkipHydration on a component with i18n content', () {
    final r = result('ngSkipHydration');
    expect(r['annotated'], isTrue);
    expect(r['skippedComponents'], 1);
    expect(r['client'], r['server']);
    expect(r['client'], contains(' Some <strong>strong</strong> items '));
    // The content of the skipped component only.
    expect(r['fresh'], isNot(contains('"after"')));
    expect(r['fresh'], contains('<strong>'));
  });

  test('updates after hydration', () {
    expect(result('simple ICUs')['states'], ['<div>1 item, 5 items</div>']);
    expect(result('live')['states'], [
      '4 <i>many</i>A<ul><li>first</li><li>row 2</li><li>row 3</li></ul><p><em>x</em></p>',
      'Z<ul><li>first</li><li>row 2</li><li>row 3</li></ul><p><em>x</em></p>',
      '<b title="t1">one</b>A!<ul><li>first</li><li>row 2</li><li>row 3</li></ul><p>!<em>x!</em>!</p>',
      '<b title="t1">one</b>A!<ul><li>row 3</li><li>first</li></ul><p>!<em>x!</em>!</p>',
    ]);
  });
}
