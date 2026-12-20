// End-to-end: Less component and global stylesheets compiled by the ngx
// builder: `.less` style URLs, inline styles and template `<style>`s in
// `inlineStyleLanguage: less`, the sibling rule of `.css` URLs, global
// `web/*.less` stylesheets, the build cache, and errors at their positions.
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

@Component(selector: 'app-root', template: '<h1>Less</h1><p class="icon">i</p>', styleUrl: 'app.less')
class AppRoot {}

@Component(selector: 'legacy-cmp', template: '<b>legacy</b>', styleUrls: ['legacy.css'])
class LegacyCmp {}

@Component(
  selector: 'inline-cmp',
  template: '<style>.tpl { .nested { order: 1 + 1; } }</style><u class="tpl">x</u>',
  styles: [r'''
@import "shared/vars";
.inline { margin: @gap * 2; }
'''],
)
class InlineCmp {}
""";

void main() {
  late Directory dir;
  String read(String rel) => File('${dir.path}/$rel').readAsStringSync();
  void write(String rel, String contents) => File('${dir.path}/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(contents);

  /// A build in a new builder (as a new `ngx build` process).
  BuildStats build({bool useCache = true, bool sourceMap = false}) => Builder(BuildOptions(
        root: dir,
        dirs: const ['lib', 'web'],
        printDiagnostics: false,
        useCache: useCache,
        styles: StyleOptions(inlineStyleLanguage: StyleLanguage.less, sassPath: '', sourceMap: sourceMap),
      )).build();

  List<String> names(Iterable<String> paths) => [for (final p in paths) p.split(Platform.pathSeparator).last]..sort();

  String defOf(String name) {
    final generated = read('lib/app.ngx.dart');
    final start = generated.indexOf('const ${name}NgDef = ');
    return generated.substring(start, generated.indexOf('\n);', start));
  }

  setUp(() {
    dir = setUpPackage({
      'lib/app.dart': _app,
      'lib/app.less': '''
@import 'shared/vars';
@import (reference) 'shared/mixins';
@import 'package:fixture/theme/colors';
@import 'nm-lib/lib';
h1 { color: @primary; border-color: @accent; }
.icon { .icon-image(); }
''',
      'lib/shared/vars.less': '@primary: red; @gap: 4px;',
      'lib/shared/mixins.less': '.icon-image() { background: url(img/icon.png); }\n',
      'lib/shared/img/icon.png': 'png',
      'lib/theme/colors.less': '@accent: purple;',
      'lib/legacy.less': '@w: 2px;\nb { width: @w; }\n',
      'node_modules/nm-lib/lib.less': '.nm-lib { display: flex; }',
      'web/styles.less': "@import '../lib/shared/vars';\nbody { margin: @gap; }\n",
      'web/_partial.less': '.never-emitted { a: b; }',
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('component and global stylesheets', () {
    final stats = build();
    expect([...stats.diagnostics, ...stats.styleDiagnostics], isEmpty);
    final app = defOf('AppRoot');
    expect(app, contains('.nm-lib[_ngcontent-%COMP%]'));
    expect(app, contains('h1[_ngcontent-%COMP%]'));
    expect(app, contains('color: red;'));
    expect(app, contains('border-color: purple;'));
    expect(app, contains('media/icon-PVIPRHR2.png'));
    expect(read('web/media/icon-PVIPRHR2.png'), 'png');
    expect(defOf('LegacyCmp'), contains('width: 2px;'));
    final inline = defOf('InlineCmp');
    expect(inline, contains('margin: 8px;'));
    expect(inline, contains('.tpl[_ngcontent-%COMP%]   .nested[_ngcontent-%COMP%]'));
    expect(inline, contains('order: 2;'));
    final css = read('web/styles.css');
    expect(css, startsWith('/* GENERATED CODE - DO NOT MODIFY BY HAND. Compiled by ngx from styles.less. */\n'));
    expect(css, contains('body {\n  margin: 4px;\n}'));
    expect(File('${dir.path}/web/_partial.css').existsSync(), isFalse);
  });

  test('the build cache tracks imports, and deleting the stylesheet deletes its CSS', () {
    expect(build().errors, 0);
    final unchanged = build();
    expect(unchanged.recompiledPaths, isEmpty);
    expect(unchanged.compiledStylesheets, isEmpty);

    write('lib/shared/vars.less', '@primary: red; @gap: 6px;');
    final edited = build();
    expect(names(edited.recompiledPaths), ['app.dart']);
    expect(names(edited.compiledStylesheets), ['styles.less']);
    expect(read('web/styles.css'), contains('margin: 6px;'));

    // Looked for before the one of node_modules.
    write('lib/nm-lib/lib.less', '.shadow { a: b; }');
    expect(names(build().recompiledPaths), ['app.dart']);
    expect(defOf('AppRoot'), allOf(contains('.shadow'), isNot(contains('.nm-lib'))));
    expect(build(useCache: false).writtenPaths, isEmpty);

    File('${dir.path}/web/styles.less').deleteSync();
    build();
    expect(File('${dir.path}/web/styles.css').existsSync(), isFalse);
  });

  test('stylesheets that compile to the same file', () {
    write('web/styles.scss', 'body { from: scss; }');
    final stats = build();
    expect(stats.styleDiagnostics.single.message,
        'Both styles.scss and styles.less compile to styles.css; this one is ignored.');
    expect(read('web/styles.css'), contains('from: scss;'));
  });

  test('source maps of global stylesheets', () {
    expect(build(sourceMap: true).errors, 0);
    expect(read('web/styles.css.map'), contains('"web/styles.less"'));
  });

  test('errors at the exact file, line and column', () {
    write('lib/bad.dart', r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'bad-url', template: '-', styleUrl: 'bad.less')
class BadUrl {}

@Component(selector: 'bad-inline', template: '-', styles: [r'''.a {
  color: @nope;
}'''])
class BadInline {}
""");
    write('lib/bad.less', "@import 'broken';\n");
    write('lib/broken.less', '.b {\n  .missing();\n}\n');
    write('web/styles.less', '\nbody { margin: @gap; }\n');
    String describe(NgxDiagnostic d) {
      final loc = d.location;
      final file = (d.filePath ?? d.library.path).split(Platform.pathSeparator).last;
      return '$file:${loc.line}:${loc.column} ${d.isError ? 'error' : 'warning'} ${d.message}';
    }

    final stats = build();
    final all = stats.diagnostics.map(describe).toList();
    expect(all, unorderedEquals([
      'broken.less:2:3 error .missing is undefined',
      'bad.dart:7:10 error variable @nope is undefined',
    ]));
    expect('${stats.styleDiagnostics.single}', endsWith('styles.less:2:16: error: variable @gap is undefined'));
    // The errors are reported again from the cache.
    expect(build().diagnostics.map(describe), unorderedEquals(all));
  });
}
