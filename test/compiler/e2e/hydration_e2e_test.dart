// End-to-end: non-destructive hydration of compiled templates. The fixture
// renders its apps on the server with `provideClientHydration()`, then
// hydrates the server HTML with a browser-like application over the SSR DOM
// and checks that the server-rendered nodes are reused (ports of
// platform-server/test/hydration_spec.ts, full_app_hydration_spec.ts,
// incremental_hydration_spec.ts and event_replay_spec.ts scenarios).
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  final sections = <String, String>{};
  final checks = <String, String>{};

  setUpAll(() async {
    dir = setUpFixture('fixture_hydration');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}');
    String? section;
    final buffer = StringBuffer();
    void flush() {
      if (section != null) sections[section] = buffer.toString();
      buffer.clear();
    }

    for (final line in const LineSplitter().convert(run.stdout as String)) {
      if (line.startsWith('=== ')) {
        flush();
        section = line.substring(4);
      } else if (line.startsWith('CHECK ')) {
        final colon = line.indexOf(': ');
        checks[line.substring(6, colon)] = line.substring(colon + 2);
      } else {
        buffer.writeln(line);
      }
    }
    flush();
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  void expectChecks(List<String> names) {
    for (final name in names) {
      expect(checks[name], 'ok', reason: name);
    }
  }

  group('server annotation', () {
    test('ngh attributes, integrity marker and hydration data', () {
      final html = sections['SERVER']!;
      expect(html, contains('<body><!--nghm-->'));
      expect(html, matches(RegExp(r'<app-root ngh="\d+"')));
      expect(html, matches(RegExp(r'<child-cmp id="child" ngh="\d+">')));
      expect(html, contains('"__nghData__":['));
      // Skipped components are not annotated, nor their content.
      expect(html, contains('<skip-cmp ngskiphydration=""><span class="skip">skip 3</span></skip-cmp>'));
      // So are components using i18n blocks (without `withI18nSupport()`).
      expect(html, contains('<i18n-cmp ngskiphydration=""><p class="i18n">Hi ngx!</p></i18n-cmp>'));
      // Consecutive identical @for views are serialized once.
      expect(html, contains('"i":"f","r":1,"x":3'));
    });

    test('text node markers', () {
      final html = sections['SERVER']!;
      expect(html, contains('<p id="texts"><!--ngetn-->A<!---->x<!--ngtns-->y<!---->B</p>'));
    });

    test('event replay: jsaction attributes and inline scripts', () {
      final html = sections['SERVER']!;
      expect(html, contains('<button id="btn" jsaction="click:;">'));
      expect(html, contains('<body><!--nghm--><script type="text/javascript" id="ng-event-dispatch-contract">'));
      expect(html, contains('<script>window.__jsaction_bootstrap(document.body,"ng",["click"],[]);</script>'));
    });

    test('event replay scripts get the CSP nonce', () {
      final html = sections['NONCE']!;
      expect(html, contains('<script nonce="n0nce" type="text/javascript" id="ng-event-dispatch-contract">'));
      expect(html, contains('<script nonce="n0nce">window.__jsaction_bootstrap('));
    });

    test('incremental hydration: main content, block ids and jsaction', () {
      final html = sections['DEFER SERVER']!;
      expect(html, contains('<p id="incr-main" jsaction="click:;keydown:;" ngb="d0">main 0</p><!--ngh=d0-->'));
      expect(html, contains('<p id="when-main">when</p><!--ngh=d1-->'));
      expect(html, contains('<p id="never-main">never</p><!--ngh=d2-->'));
      // Blocks without hydrate triggers render their placeholder.
      expect(html, contains('<i id="regular-ph">ph</i>'));
      expect(html, contains('"__nghDeferData__":{"d0":{"r":1,"s":2},"d1":{"r":1,"s":2},"d2":{"r":1,"s":2},"d3":{"r":1,"s":2}}'));
      expect(html, contains('window.__jsaction_bootstrap(document.body,"ng",["click","keydown"],[]);'));
    });

    test('without incremental hydration, hydrate triggers are ignored', () {
      final html = sections['NO INCREMENTAL']!;
      expect(html, contains('<div id="incr"><i>ph</i><!----></div>'));
      expect(html, isNot(contains('__nghDeferData__')));
      expect(html, isNot(contains('jsaction')));
    });
  });

  test('hydration reuses the server-rendered nodes', () {
    expectChecks([
      'same title node',
      'same if node',
      'same child node',
      'same projected node',
      'same dynamic component node',
      'same template outlet node',
      'same structural directive node',
      'same for nodes',
      'no new nodes',
      'texts',
      'dropped content not in DOM',
      'stats',
    ]);
  });

  test('ngSkipHydration and i18n components render from scratch',
      () => expectChecks(['skip component re-rendered', 'i18n component re-rendered']));

  test('annotations and markers are removed, unclaimed views cleaned up',
      () => expectChecks(['no ngh attribute left', 'no text markers left', 'no dehydrated views left']));

  test('the hydrated application updates', () => expectChecks(['updates after hydration', 'for rows kept']));

  test('content differing from the server is re-rendered',
      () => expectChecks(['mismatch if', 'mismatch for', 'mismatch switch', 'mismatch projected if removed']));

  test('incremental hydration', () {
    expectChecks([
      'dehydrated blocks kept',
      'no placeholder rendered',
      'regular defer loads',
      'hydrate when keeps node',
      'hydrate on interaction keeps node',
      'hydrate never kept',
      'hydrated block is live',
      'deferred dependencies rendered by the server',
      'deferred dependencies wait for the hydrate trigger',
      'deferred dependencies loaded before hydrating',
      'hydrated deferred component is live',
    ]);
  });

  test('regular @defer placeholders hydrate', () => expectChecks(['placeholder hydrated']));

  test('server without hydration: the browser renders from scratch and warns',
      () => expectChecks(['no annotation without hydration', 'renders from scratch', 'NG0505 warning']));

  test('the browser side compiles with dart2js', () async {
    final out = '${dir.path}/build/main.dart.js';
    final run = await Process.run(
        Platform.resolvedExecutable, ['compile', 'js', '-O1', '--no-source-maps', '-o', out, 'web/main.dart'],
        workingDirectory: dir.path);
    expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
    final js = File(out).readAsStringSync();
    // The early event contract the server inlined, read back by event replay.
    expect(js, contains('_ejsas'));
    expect(js, contains('__nghData__'));
    // The deferred library of the `@defer (hydrate ...)` block.
    final parts = [
      for (final f in Directory('${dir.path}/build').listSync())
        if (f is File && f.path.endsWith('.part.js')) f.readAsStringSync(),
    ];
    // (The parent view creates the host element; the component's view and
    // template are in the part file.)
    expect(parts.where((p) => p.contains('_LazyPanelView')), hasLength(1));
    expect(js, isNot(contains('_LazyPanelView')));
  });

  group('@boundary', () {
    test('the server renders the main content or the matching @error block', () {
      final html = sections['BOUNDARY SERVER']!;
      expect(html, matches(RegExp(r'<p id="bnd-main">main ok</p><!--[^>]*-->')));
      expect(html, contains('<p id="bnd-fallback">fallback Bad state: always</p>'));
      expect(html, isNot(contains('bnd-late')));
    });

    test('the client hydrates the boundaries and routes later errors to them', () {
      expectChecks([
        'boundary main content hydrated',
        'boundary fallback rendered once',
        'boundary no dehydrated views left',
        'boundary client error reported',
        'boundary catches errors after hydration',
      ]);
    });
  });

  test('every check ran', () {
    final failed = {
      for (final e in checks.entries)
        if (e.value != 'ok') e.key: e.value,
    };
    expect(failed, isEmpty);
    expect(checks.length, greaterThanOrEqualTo(43));
  });
}
