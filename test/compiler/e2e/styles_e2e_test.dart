// End-to-end: component styles and view encapsulation compiled by the ngx
// builder (fixture_styles), rendered on the server (SSR styles with
// `ng-app-id` and the CSP nonce, shadow DOM rendered as emulated) and with
// browser semantics over the server output (SSR styles reused, shadow roots
// attached, styles removed with the last component using them). The web
// entry point is compiled with dart2js, so the package:web renderer builds.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  late List<String> out;
  late String generated;

  setUpAll(() async {
    dir = setUpFixture('fixture_styles');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    generated = File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}\n$generated');
    out = (run.stdout as String).replaceAll('\r\n', '\n').split('---\n');
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  /// The id of component [name] in the generated library.
  String idOf(String name) {
    final m = RegExp("const ${name}NgDef = ngx.ComponentDef<$name>\\([^;]*?id: '(c\\d+)'", dotAll: true)
        .firstMatch(generated);
    expect(m, isNotNull, reason: 'no id for $name');
    return m![1]!;
  }

  String defOf(String name) {
    final start = generated.indexOf('const ${name}NgDef = ');
    return generated.substring(start, generated.indexOf('\n);', start));
  }

  test('compiled definitions', () {
    // Encapsulation is applied by the renderers: views do not add the
    // attributes themselves.
    expect(generated, isNot(matches(RegExp(r'setAttribute\([^;]*_ng(content|host)'))));
    final app = defOf('AppRoot');
    // Styles in Angular's order (styleUrls, template <link>, styles, template
    // <style>), shimmed with the %COMP% placeholder, CSS variables with the
    // %NS% namespace placeholder (`--global--` opts out).
    final order = [
      'p[_ngcontent-%COMP%] { margin: 1px; }',
      'em[_ngcontent-%COMP%] { color: gray; }',
      '[_nghost-%COMP%] { display: block;',
      'h1[_ngcontent-%COMP%] { font-weight: bold; }',
    ];
    var at = 0;
    for (final s in order) {
      final i = app.indexOf(s, at);
      expect(i, greaterThan(at), reason: 'missing or out of order: $s\n$app');
      at = i;
    }
    expect(app, contains('--%NS%accent: blue;'));
    expect(app, contains('var(--%NS%accent)'));
    expect(app, contains('var(--ink)'));
    expect(app, contains('encapsulation: ngx.ViewEncapsulation.emulated'));
    expect(defOf('ShadowCard'), contains("styles: ['.c { color: green; }']"));
    expect(defOf('ShadowCard'), contains('encapsulation: ngx.ViewEncapsulation.shadowDom'));
    expect(defOf('IsoBox'), contains('encapsulation: ngx.ViewEncapsulation.experimentalIsolatedShadowDom'));
    expect(defOf('PlainNote'), contains('encapsulation: ngx.ViewEncapsulation.none'));
    // Emulated without styles: compiled without encapsulation.
    expect(defOf('NoStyle'), contains('encapsulation: ngx.ViewEncapsulation.none'));
    expect(defOf('NoStyle'), isNot(contains('styles:')));
    // `[style.--size]` is namespaced too.
    expect(generated, contains("'--%NS%size'"));
    // Ids are `c<hash>` (Angular's getComponentId) and distinct.
    final ids = {
      for (final n in ['AppRoot', 'ShadowCard', 'PlainNote', 'IsoBox', 'NoStyle']) idOf(n)
    };
    expect(ids, hasLength(5));
  });

  test('server: styles in the head with ng-app-id and the CSP nonce, shadow DOM as emulated', () {
    final html = out[0];
    final app = idOf('AppRoot');
    final card = idOf('ShadowCard');
    final head = html.substring(html.indexOf('<head>'), html.indexOf('</head>'));
    // One element per style, in order.
    final styles = RegExp(r'<style nonce="n0nce" ng-app-id="ng">([^<]*)</style>').allMatches(head).toList();
    // In creation order (<plain-note> is created by the @if block during
    // change detection, after the creation pass).
    expect(styles.map((m) => m[1]!).toList(), [
      'p[_ngcontent-ng-$app] { margin: 1px; }',
      'em[_ngcontent-ng-$app] { color: gray; }',
      '[_nghost-ng-$app] { display: block; --accent: blue; } h1[_ngcontent-ng-$app] { color: var(--accent); } '
          'em[_ngcontent-ng-$app] { color: var(--ink); }',
      'h1[_ngcontent-ng-$app] { font-weight: bold; }',
      '.c { color: green; }',
      'i { color: red; }',
      '.note { margin: 0; }',
    ]);
    expect(head, isNot(contains('%COMP%')));
    expect(head, isNot(contains('%NS%')));
    expect(head, contains('--accent: blue;'));
    expect(html, matches(RegExp('<app-root [^>]*_nghost-ng-$app=""')));
    expect(html, contains('<h1 _ngcontent-ng-$app="">Styles</h1>'));
    expect(html, contains('<p _ngcontent-ng-$app="" style="--size: 2px;">sized</p>'));
    // Shadow DOM is emulated on the server; its styles are not scoped.
    expect(
        html,
        contains('<shadow-card _ngcontent-ng-$app="" _nghost-ng-$card=""><div _ngcontent-ng-$card="" class="c">'
            '<b _ngcontent-ng-$app="">projected</b></div></shadow-card>'));
    expect(html, isNot(contains('shadowrootmode')));
    expect(html, contains('<plain-note _ngcontent-ng-$app=""><span class="note">note</span></plain-note>'));
    expect(html, contains('<no-style _ngcontent-ng-$app=""><u>u</u></no-style>'));
  });

  test('browser: SSR styles are reused and shadow roots attached', () {
    final html = out[1];
    final app = idOf('AppRoot');
    final head = html.substring(html.indexOf('<head>'), html.indexOf('</head>'));
    expect(head, isNot(contains('ng-app-id')));
    // Not duplicated: the 7 elements rendered on the server, the used ones
    // marked as reused (the shadow DOM styles live in the shadow roots).
    expect(RegExp('<style').allMatches(head), hasLength(7));
    expect(RegExp('<style nonce="n0nce" ng-style-reused="">').allMatches(head), hasLength(5));
    expect(head, contains('<style nonce="n0nce">.c { color: green; }</style>'));
    expect(head, contains('<style nonce="n0nce">i { color: red; }</style>'));
    // The shadow root has its own styles, the application's styles, and the
    // projected content.
    final card =
        RegExp('<shadow-card _ngcontent-ng-$app=""><template shadowrootmode="open">(.*?)</template></shadow-card>')
            .firstMatch(html);
    expect(card, isNotNull, reason: html);
    final shadow = card![1]!;
    // As Angular's SharedStylesHost.addHost, the shadow root gets every
    // inline style known to the host (including the server-rendered ones
    // not used on the client), then its own styles.
    expect(shadow, startsWith('<style>p[_ngcontent-ng-$app] { margin: 1px; }</style>'));
    expect(shadow, contains('<style ng-style-reused="">.note { margin: 0; }</style>'));
    expect(shadow,
        endsWith('<style>.c { color: green; }</style><div class="c"><b _ngcontent-ng-$app="">projected</b></div>'));
    // Isolated: only its own styles.
    expect(
        html,
        contains('<iso-box _ngcontent-ng-$app=""><template shadowrootmode="open"><style>i { color: red; }</style>'
            '<i>iso</i></template></iso-box>'));
  });

  test('browser: styles go away with the last component using them', () {
    final before = out[1];
    final after = out[2];
    expect(before, contains('.note { margin: 0; }'));
    expect(after, isNot(contains('.note')));
    expect(after, isNot(contains('<plain-note')));
    // Other styles stay.
    expect(after, contains('.c { color: green; }'));
  });

  test('ShadowDom selectors must be valid custom element names (NG2009)', () {
    final bad = File('${dir.path}/lib/bad.dart')..writeAsStringSync(r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'shadowcard', template: '', encapsulation: ViewEncapsulation.shadowDom)
class NoHyphen {}

@Component(selector: 'Shadow-card', template: '', encapsulation: ViewEncapsulation.experimentalIsolatedShadowDom)
class Upper {}

@Component(selector: '[shadow]', template: '', encapsulation: ViewEncapsulation.shadowDom)
class Attr {}
""");
    try {
      final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
      final messages = {for (final d in stats.diagnostics) '${d.code}: ${d.message}'};
      expect(messages, {
        'NG2009: Selector of a component that uses ViewEncapsulation.ShadowDom must contain a hyphen.',
        'NG2009: Selector of a ShadowDom-encapsulated component must start with a lower case letter.',
      });
    } finally {
      bad.deleteSync();
      final generated = File('${dir.path}/lib/bad.ngx.dart');
      if (generated.existsSync()) generated.deleteSync();
    }
  });

  test('externalRuntimeStyles links styleUrls', () {
    final pkg = setUpPackage({
      'lib/ext.dart': """
import 'package:ngx_next/core.dart';

@Component(selector: 'ext-cmp', template: '<b>x</b>', styleUrls: ['ext.css'], styles: ['b { color: red; }'])
class Ext {}
""",
      'lib/ext.css': 'b { margin: 0; }',
    });
    try {
      final stats =
          Builder(BuildOptions(root: pkg, dirs: const ['lib'], printDiagnostics: false, externalRuntimeStyles: true))
              .build();
      expect(stats.errors, 0);
      final code = File('${pkg.path}/lib/ext.ngx.dart').readAsStringSync();
      expect(code, contains("externalStyles: ['packages/fixture/ext.css'],"));
      expect(code, isNot(contains('margin')));
      expect(code, contains('b[_ngcontent-%COMP%]'));
    } finally {
      pkg.deleteSync(recursive: true);
    }
  });

  test('the browser entry point compiles with dart2js', () async {
    final js = '${dir.path}/build/main.js';
    final r = await Process.run(Platform.resolvedExecutable, ['compile', 'js', '-O1', '-o', js, 'web/main.dart'],
        workingDirectory: dir.path);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(File(js).readAsStringSync(), contains('attachShadow'));
  });
}
