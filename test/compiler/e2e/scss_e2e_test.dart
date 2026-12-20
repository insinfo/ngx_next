// End-to-end: Sass component and global stylesheets compiled by the ngx
// builder (Angular CLI parity): `.scss` / `.sass` style URLs with partials,
// `@use ... with`, Dart `package:` and node_modules modules, url() resources,
// inline styles in `inlineStyleLanguage`, template `<style>`s, the
// sass_builder `.css` rule, encapsulation of the compiled CSS, global
// `web/*.scss` stylesheets, and errors / warnings at their positions.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/compiler/ngx/metadata.dart' show NgxDiagnostic;
import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

const _app = r"""
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-root',
  template: '<h1>Sass</h1><p class="icon">i</p>',
  styleUrl: 'app.scss',
)
class AppRoot {}

@Component(
  selector: 'legacy-cmp',
  template: '<b>legacy</b>',
  styleUrls: ['legacy.css'],
)
class LegacyCmp {}

@Component(
  selector: 'real-css',
  template: '<i>real</i>',
  styleUrls: ['real.css'],
)
class RealCss {}

@Component(
  selector: 'inline-cmp',
  template: '<style>.tpl { .nested { order: 1; } }</style><u class="tpl">x</u>',
  styles: [r'''
@use "shared/vars";
.inline { margin: vars.$gap * 2; }
'''],
)
class InlineCmp {}

@Component(
  selector: 'indented-cmp',
  template: '<s>indented</s>',
  styleUrl: 'indented.sass',
  encapsulation: ViewEncapsulation.none,
)
class IndentedCmp {}
""";

Map<String, String> _files() => {
      'lib/app.dart': _app,
      'lib/shared/_vars.scss': r'$primary: blue !default; $gap: 4px;',
      'lib/shared/_mixins.scss': '@mixin icon { background: url(img/icon.png); }\n',
      'lib/shared/img/icon.png': 'png',
      'lib/theme/_colors.scss': r'$accent: purple;',
      'lib/app.scss': r'''
@use 'shared/vars' with ($primary: red);
@use 'shared/mixins';
@use 'package:fixture/theme/colors';
@use 'nm-lib';
h1 { color: vars.$primary; border-color: colors.$accent; }
.icon { @include mixins.icon; }
''',
      'lib/legacy.scss': '\$w: 2px;\nb { width: \$w; }\n',
      'lib/real.css': 'i { color: black; }',
      'lib/real.scss': 'i { color: white; }',
      'lib/indented.sass': 's\n  text-decoration: line-through\n',
      'node_modules/nm-lib/package.json': '{"name":"nm-lib","exports":{".":{"sass":"./_index.scss"}}}',
      'node_modules/nm-lib/_index.scss': '.nm-lib { display: flex; }',
      'web/styles.scss': "@use '../lib/shared/vars';\nbody { margin: vars.\$gap; }\n",
      'web/_partial.scss': '.never-emitted { a: b; }',
    };

void main() {
  late Directory dir;
  late String generated;
  late BuildStats stats;

  setUpAll(() {
    dir = setUpPackage(_files());
    stats = Builder(BuildOptions(
      root: dir,
      dirs: const ['lib', 'web'],
      printDiagnostics: false,
      styles: StyleOptions(inlineStyleLanguage: StyleLanguage.scss, sassPath: ''),
    )).build();
    generated = File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  String defOf(String name) {
    final start = generated.indexOf('const ${name}NgDef = ');
    return generated.substring(start, generated.indexOf('\n);', start));
  }

  test('builds without diagnostics', () {
    expect(stats.diagnostics, isEmpty);
    expect(stats.styleDiagnostics, isEmpty);
  });

  test('styleUrl .scss: partials, @use with, package: and node_modules modules, url() resources, encapsulated', () {
    final app = defOf('AppRoot');
    expect(app, contains('.nm-lib[_ngcontent-%COMP%]'));
    expect(app, contains('h1[_ngcontent-%COMP%]'));
    expect(app, contains('color: red;'));
    expect(app, contains('border-color: purple;'));
    expect(app, contains('url("./media/icon-PVIPRHR2.png")'));
    expect(File('${dir.path}/web/media/icon-PVIPRHR2.png').readAsStringSync(), 'png');
  });

  test('sass_builder rule: a missing .css style URL compiles the sibling .scss; a real .css wins', () {
    expect(defOf('LegacyCmp'), contains('width: 2px;'));
    expect(defOf('RealCss'), contains('color: black;'));
    expect(defOf('RealCss'), isNot(contains('white')));
  });

  test('inline styles and inline template <style> use inlineStyleLanguage', () {
    final inline = defOf('InlineCmp');
    expect(inline, contains('margin: 8px;'));
    expect(inline, contains('.tpl[_ngcontent-%COMP%]   .nested[_ngcontent-%COMP%]'));
  });

  test('indented .sass style URL', () {
    expect(defOf('IndentedCmp'), contains('text-decoration: line-through;'));
  });

  test('global web/*.scss stylesheets are compiled next to them; partials are not', () {
    final css = File('${dir.path}/web/styles.css').readAsStringSync();
    expect(css, startsWith('/* GENERATED CODE - DO NOT MODIFY BY HAND. Compiled by ngx from styles.scss. */\n'));
    expect(css, contains('body {\n  margin: 4px;\n}'));
    expect(File('${dir.path}/web/_partial.css').existsSync(), isFalse);
  });

  group('diagnostics', () {
    late Directory bad;
    late BuildStats badStats;
    setUpAll(() {
      bad = setUpPackage({
        'lib/bad.dart': r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'bad-url', template: '-', styleUrl: 'bad.scss')
class BadUrl {}

@Component(selector: 'bad-inline', template: '-', styles: [r'''.a {
  color: $nope;
}'''])
class BadInline {}

@Component(selector: 'warns', template: '-', styleUrl: 'warns.scss')
class Warns {}

@Component(selector: 'less-cmp', template: '-', styleUrl: 'x.less')
class LessCmp {}
""",
        'lib/bad.scss': "@use 'broken';\n",
        'lib/_broken.scss': '.b {\n  width: 1px +;\n}\n',
        'lib/warns.scss': '@warn "careful";\n.w { a: b; }\n',
        'lib/x.less': '@c: red;',
      });
      badStats = Builder(BuildOptions(
        root: bad,
        dirs: const ['lib'],
        printDiagnostics: false,
        styles: StyleOptions(inlineStyleLanguage: StyleLanguage.scss, sassPath: ''),
      )).build();
    });
    tearDownAll(() => bad.deleteSync(recursive: true));

    String describe(NgxDiagnostic d) {
      final loc = d.location;
      final file = (d.filePath ?? d.library.path).split(Platform.pathSeparator).last;
      return '$file:${loc.line}:${loc.column} ${d.isError ? 'error' : 'warning'} ${d.message}';
    }

    test('errors and warnings at the exact file, line and column', () {
      final all = badStats.diagnostics.map(describe).toList();
      expect(all, contains('_broken.scss:2:15 error Expected expression.'));
      // The inline style starts on line 6 of bad.dart; the error is on its second line.
      expect(all, contains('bad.dart:7:10 error Undefined variable.'));
      expect(all, contains('warns.scss:1:1 warning careful'));
      expect(all.where((d) => d.contains('Less stylesheets are not supported')), hasLength(1));
      expect(badStats.errors, 3);
    });
  });
}
