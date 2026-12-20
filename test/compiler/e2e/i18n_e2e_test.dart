// End-to-end: i18n templates (elements, interpolations, blocks, ICUs, attributes, projection)
// compiled by the ngx builder and rendered on the server, translated at runtime
// (`loadTranslations`) and with the translations inlined at build time (`-Dngx.locale=fr`).
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

Future<String> _run(Directory dir, List<String> args) async {
  // The app writes UTF-8 (the default would be the ANSI code page on Windows).
  final run = await Process.run(Platform.resolvedExecutable, args,
      workingDirectory: dir.path, stdoutEncoding: utf8, stderrEncoding: utf8);
  if (run.exitCode != 0) {
    final gen = File('${dir.path}/lib/app.ngx.dart');
    fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}\n${gen.existsSync() ? gen.readAsStringSync() : ''}');
  }
  return (run.stdout as String).replaceAll('\r\n', '\n');
}

/// Section [id] of [html] (`<section id="id">...</section>`, sections are not nested).
String _section(String html, String id) {
  final start = html.indexOf('<section id="$id">');
  expect(start, isNonNegative, reason: 'missing section $id');
  return html.substring(start + '<section id="$id">'.length, html.indexOf('</section>', start));
}

void main() {
  late Directory dir;
  late List<String> runtime;
  late List<String> inline;
  late String untranslated;
  late BuildStats inlineStats;

  setUpAll(() async {
    dir = setUpFixture('fixture_i18n');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    runtime = (await _run(dir, ['run', 'bin/main.dart'])).split('---\n');

    // Inline mode: the translations of a JSON translation file compiled into the messages.
    final json = File('${dir.path}/messages.fr.json')..writeAsStringSync(await _run(dir, ['run', 'bin/main.dart', 'json']));
    inlineStats = Builder(BuildOptions(
      root: dir,
      dirs: const ['lib', 'bin'],
      translations: {
        'fr': [json.path],
      },
    )).build();
    expect(inlineStats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    inline = (await _run(dir, ['run', '-Dngx.locale=fr', 'bin/main.dart', 'inline'])).split('---\n');
    // Other locales fall back to `$localize` (no runtime translations: the source messages).
    untranslated = (await _run(dir, ['run', 'bin/main.dart', 'inline'])).split('---\n').first;
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  for (final mode in ['runtime', 'inline']) {
    List<String> out() => mode == 'runtime' ? runtime : inline;

    group('$mode translations:', () {
      test('text, interpolations and pipes', () {
        final html = out()[0];
        expect(_section(html, 'text'), '<div>texte</div>');
        expect(_section(html, 'interpolation'), '<div>Bonjour Angular!</div>');
        // Placeholders reordered by the translation.
        expect(_section(html, 'pipes'), '<div> : ANGULAR (fr)</div>');
        expect(_section(out()[1], 'interpolation'), '<div>Bonjour John!</div>');
        expect(_section(out()[1], 'pipes'), '<div>3 : JOHN (fr)</div>');
      });

      test('elements are translated, moved and removed', () {
        final html = out()[0];
        expect(_section(html, 'elements'), '<div>Bonjour <span>monde</span> et <div>univers</div>!</div>');
        // `<b>` is not in the translation: removed; the element after the message keeps its place.
        expect(_section(html, 'removing'), '<div>Bonjour <span>monde</span></div><div>!</div>');
        expect(_section(html, 'moving'), '<div>Salut <div>univers</div> et <span>monde</span>!</div>');
        // Several messages and translated attributes in one view.
        expect(_section(html, 'multiple'),
            '<a>traduction Angular</a> hello <b title="start Angular middle 0 end"><p></p><span>traduction</span></b>');
        expect(_section(html, 'empty'), '<div></div>');
      });

      test('structural directives, ng-container and ng-template', () {
        expect(_section(out()[0], 'directive'), '<div>Contenu: <div>avant<span>milieu</span>après</div>!</div>');
        expect(_section(out()[1], 'directive'), '<div>Contenu: !</div>');
        expect(_section(out()[0], 'container'), 'texte');
        expect(_section(out()[0], 'template'), 'Bonjour Angular');
        expect(_section(out()[1], 'template'), 'Bonjour John');
      });

      test('control flow blocks inside messages', () {
        final states = out();
        expect(_section(states[0], 'if'), '<div>Contenido: antes<span>cero</span>después!</div>');
        expect(_section(states[1], 'if'), '<div>Contenido: antes<div>uno</div>después!</div>');
        expect(_section(states[2], 'if'), '<div>Contenido: antes<button>si no</button>después!</div>');
        expect(_section(states[0], 'boundary'), '<div>Contenu: avant<span>ok</span>après!</div>');
        expect(_section(states[1], 'boundary'), '<div>Contenu: avant<b>échec</b>après!</div>');
        expect(_section(states[0], 'switch'), '<div>Contenido: antes<span>cero</span>después</div>');
        expect(_section(states[1], 'switch'), '<div>Contenido: antes<div>uno</div>después</div>');
        expect(_section(states[2], 'switch'), '<div>Contenido: antes<button>si no</button>después</div>');
        expect(_section(states[0], 'for'),
            '<div>Contenido: antes<span>medio</span>despuésantes<span>medio</span>despuésantes<span>medio</span>después!</div>');
        expect(_section(states[1], 'for'), '<div>Contenido: antes<div>vacío</div>después!</div>');
        expect(_section(states[3], 'for'),
            '<div>Contenido: antes<span>medio</span>despuésantes<span>medio</span>después!</div>');
        // `@defer` content renders at the block's anchor (after the message, as in Angular).
        expect(_section(states[0], 'defer'), '<div>Contenido: !before<div>marcador de posición</div>after</div>');
        expect(_section(states[2], 'defer'), '<div>Contenido: !before<span>medio</span>after</div>');
      });

      test('ICUs', () {
        final states = out();
        expect(_section(states[0], 'icu-root'), 'autre');
        expect(_section(states[0], 'icu-multiple'), '<div>[Angular] / aucun <b>email</b>!</div>');
        expect(_section(states[1], 'icu-multiple'), '<div>[John] / un <i>email</i></div>');
        expect(_section(states[2], 'icu-multiple'), '<div>[John] / 4 <span title="John">emails</span></div>');
        // Nested ICUs.
        expect(_section(states[0], 'icu-nested'), '<div>zéro</div>');
        expect(_section(states[1], 'icu-nested'), '<div>1 chiens!</div>');
        expect(_section(states[2], 'icu-nested'), '<div>4 chiens!</div>');
        // ICU inside a structural directive.
        expect(_section(states[0], 'icu-if'), '<div><span>[Angular]</span></div>');
        expect(_section(states[1], 'icu-if'), '<div></div>');
        expect(_section(states[2], 'icu-if'), '<div><span>[John]</span></div>');
        // ICUs per `@for` iteration.
        expect(_section(states[0], 'icu-for'), '<ul><li><b>un</b>;</li><li><i>deux</i>;</li><li>;</li></ul>');
        expect(_section(states[3], 'icu-for'), '<ul><li><i>deux</i>;</li><li><b>un</b>;</li></ul>');
        // Custom ids, no `other` case: nothing when no case matches.
        expect(_section(states[0], 'icu-no-other'), '<div></div> - <div></div>');
        expect(_section(states[1], 'icu-no-other'), '<div>un (select)</div> - <div>un (plural)</div>');
      });

      test('ICU case attributes are sanitized', () {
        expect(_section(out()[0], 'icu-attrs'), '<div><span class="c" label="l">Angular!</span></div>');
        expect(_section(out()[1], 'icu-attrs'), '<div><a href="unsafe:blocked" title="t John">lien</a></div>');
      });

      test('i18n attributes', () {
        expect(_section(out()[0], 'attrs'), '<img title="Bonjour" alt="A Angular B">');
        expect(_section(out()[1], 'attrs'), '<img title="Bonjour" alt="A John B">');
      });

      test('content projection', () {
        expect(_section(out()[0], 'projection'), '<child-cmp><p>Bonjour <b>Angular</b> !</p></child-cmp>');
        expect(_section(out()[1], 'projection'), '<child-cmp><p>Bonjour <b>John</b> !</p></child-cmp>');
        expect(_section(out()[0], 'slots'),
            '<slots-cmp><header><b>gras</b></header><main><i>italique</i> Texte </main></slots-cmp>');
      });

      test('plural cases follow the rules of LOCALE_ID', () {
        expect(out()[4].trim(),
            'aucun e-mail|quelques e-mails|un e-mail|quelques e-mails|beaucoup d’e-mails|aucun e-mail');
      });
    });
  }

  test('inline mode renders the same as runtime translations', () {
    expect(inline, runtime);
    expect(inlineStats.translationDiagnostics, isEmpty);
  });

  test('inline build falls back to the source messages for other locales', () {
    expect(_section(untranslated, 'interpolation'), '<div>Hello Angular!</div>');
    expect(_section(untranslated, 'text'), '<div>text</div>');
    expect(untranslated, isNot(contains('Bonjour')));
  });

  test('missing translations are reported per locale', () {
    final json = File('${dir.path}/messages.de.json')..writeAsStringSync('{"locale":"de","translations":{}}');
    final stats = Builder(BuildOptions(
      root: dir,
      dirs: const ['lib', 'bin'],
      printDiagnostics: false,
      translations: {
        'de': [json.path],
      },
    )).build();
    expect(stats.errors, 0);
    expect(stats.warnings, greaterThan(0));
    expect(stats.translationDiagnostics.first, startsWith('warning [de]: No translation found for'));
  });
}
