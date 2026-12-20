// Minification and source maps of compiled stylesheets (StyleOptions.minify
// / sourceMap): the esbuild CSS port applied to Sass output and plain CSS,
// legal comments per stylesheet kind, map sources and composition with the
// Sass source map (through `@use` partials, inline styles, ShadowCss),
// input maps of CSS files, the `vendor` option and caching.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/compiler/shadow_css.dart' show encapsulateStyle;
import 'package:ngx_next/src/compiler/styles/browser_targets.dart' show loadBrowserTargets;
import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:ngx_next/src/compiler/styles/stylesheet_compiler.dart';
import 'package:ngx_next/src/third_party/esbuild_css/source_map.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root;

  String path(String rel) => p.join(root, p.joinAll(rel.split('/')));
  void write(String rel, String contents) {
    File(path(rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(contents);
  }

  StylesheetCompiler compiler(StyleOptions options, {Uri? Function(Uri)? packageUrlFor}) =>
      StylesheetCompiler(options: options, workspaceRoot: root, packageUrlFor: packageUrlFor);

  StylesheetResult compileFile(StylesheetCompiler c, String rel, {bool global = false}) =>
      c.compileFile(path(rel), File(path(rel)).readAsStringSync(), global: global);

  Map<String, Object?> json(String map) => jsonDecode(map) as Map<String, Object?>;

  /// The original (source, line, column) of the first occurrence of
  /// [needle] in [css] (0-based), through [map].
  (String, int, int)? original(String css, String map, String needle) {
    final offset = css.indexOf(needle);
    expect(offset, isNot(-1), reason: '"$needle" in $css');
    final before = css.substring(0, offset);
    final line = '\n'.allMatches(before).length;
    final column = offset - (before.lastIndexOf('\n') + 1);
    final parsed = InputSourceMap.parse(map)!;
    final m = parsed.find(line, column);
    if (m == null) return null;
    return (parsed.sources[m.sourceIndex], m.originalLine, m.originalColumn);
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ngx_styles_processing_');
    root = tmp.resolveSymbolicLinksSync();
    write('lib/shared/_colors.scss', '\$main: #ff0000;\n@mixin accent {\n  outline-color: \$main;\n}\n');
    write('lib/a.scss', "@use 'shared/colors';\n/*! a license */\n.a {\n  color: colors.\$main;\n  @include colors.accent;\n"
        '  .b { margin: 0px 0px 0px 0px; }\n}\n');
    write('lib/plain.css', '/*! plain */\n.p {\n  color: #ff0000;\n}\n');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('without minify and sourceMap', () {
    test('stylesheets are used as compiled when there is nothing to convert (no esbuild pass)', () {
      final c = compiler(StyleOptions(sassPath: ''));
      expect(compileFile(c, 'lib/plain.css').css, File(path('lib/plain.css')).readAsStringSync());
      final sass = compileFile(c, 'lib/a.scss');
      expect(sass.css, contains('margin: 0px 0px 0px 0px;'));
      expect(sass.sourceMap, isNull);
      expect(c.processed, 0);
      expect(c.compileInline('a { color: red }', containingFile: path('lib/a.dart'), language: StyleLanguage.css, id: 'x').css,
          'a { color: red }');
    });
  });

  group('browser targets', () {
    test('only the stylesheets with something to convert are processed', () {
      write('lib/nested.css', '.a {\n  user-select: none;\n  &:hover { color: red; }\n}\n');
      write('lib/prefixed.css', '.a { -webkit-user-select: none; user-select: none }\n');
      write('lib/select.scss', '.a { .b { user-select: none; } }\n');
      final c = compiler(StyleOptions(sassPath: ''));
      expect(compileFile(c, 'lib/nested.css').css,
          '/* lib/nested.css */\n.a {\n  -webkit-user-select: none;\n  user-select: none;\n}\n.a:hover {\n  color: red;\n}\n');
      expect(c.processed, 1);
      expect(compileFile(c, 'lib/prefixed.css').css, '.a { -webkit-user-select: none; user-select: none }\n');
      expect(c.processed, 1);
      expect(compileFile(c, 'lib/select.scss').css, contains('-webkit-user-select: none;'));
      expect(
          c.compileInline('.a { .b { color: red } }', containingFile: path('lib/a.dart'), language: StyleLanguage.css, id: 'x').css,
          contains('.a .b {'));
    });

    test('are those of the options', () {
      write('lib/inset.css', '.a { inset: 0; user-select: none; }\n');
      String compile(List<String> browsers, {bool minify = false}) => compileFile(
              compiler(StyleOptions(sassPath: '', minify: minify, targets: loadBrowserTargets('.', queries: browsers))), 'lib/inset.css')
          .css!;
      expect(compile([]), '.a { inset: 0; user-select: none; }\n');
      expect(compile([], minify: true), '.a{inset:0;user-select:none}\n');
      expect(compile(['chrome 80'], minify: true), '.a{top:0;right:0;bottom:0;left:0;user-select:none}\n');
      expect(compile(['firefox 60', 'safari 16'], minify: true),
          '.a{top:0;right:0;bottom:0;left:0;-webkit-user-select:none;-moz-user-select:-moz-none;user-select:none}\n');
    });
  });

  group('minify', () {
    test('component stylesheets: minified, legal comments at the end (esbuild eof)', () {
      final c = compiler(StyleOptions(sassPath: '', minify: true));
      expect(compileFile(c, 'lib/a.scss').css, '.a{color:red;outline-color:red}.a .b{margin:0}\n/*! a license */\n');
      expect(compileFile(c, 'lib/plain.css').css, '.p{color:red}\n/*! plain */\n');
      expect(
          c.compileInline(':host { display: block }', containingFile: path('lib/a.dart'), language: StyleLanguage.css, id: 'x').css,
          ':host{display:block}\n');
    });

    test('global stylesheets: legal comments kept in place, or removed (removeSpecialComments)', () {
      expect(compileFile(compiler(StyleOptions(sassPath: '', minify: true)), 'lib/a.scss', global: true).css,
          '/*! a license */.a{color:red;outline-color:red}.a .b{margin:0}\n');
      expect(
          compileFile(compiler(StyleOptions(sassPath: '', minify: true, removeSpecialComments: true)), 'lib/a.scss',
                  global: true)
              .css,
          '.a{color:red;outline-color:red}.a .b{margin:0}\n');
    });

    test('esbuild warnings are reported, located in the CSS source', () {
      write('lib/bad.css', '.a { color: red; }\n.b { color: red;; ! }\n');
      final c = compiler(StyleOptions(sassPath: '', minify: true));
      final result = compileFile(c, 'lib/bad.css');
      expect(result.failed, isFalse);
      expect(result.diagnostics, isNotEmpty);
      final d = result.diagnostics.first;
      expect(d.isError, isFalse);
      expect(d.path, path('lib/bad.css'));
      expect(d.location().line, 2);
      final inline = c.compileInline('.b { ! }', containingFile: path('lib/a.dart'), language: StyleLanguage.css, id: 'y');
      expect(inline.diagnostics.single.inSource, isTrue);
      expect(inline.diagnostics.single.offset, 5);
    });

    test('processed results are cached', () {
      final c = compiler(StyleOptions(sassPath: '', minify: true));
      compileFile(c, 'lib/a.scss');
      compileFile(c, 'lib/plain.css');
      expect(c.processed, 2);
      c.beginBuild();
      compileFile(c, 'lib/a.scss');
      compileFile(c, 'lib/plain.css');
      expect(c.processed, 2);
      expect(c.compilations, 1);
    });
  });

  group('source maps', () {
    test('composed with the Sass map through @use partials; sources relative to the package root', () {
      final c = compiler(StyleOptions(sassPath: '', sourceMap: true));
      final result = compileFile(c, 'lib/a.scss');
      final css = result.css!;
      // Not minified: esbuild's bundler file comment, then the rules.
      expect(css, startsWith('/* lib/a.scss */\n.a {\n  color: #ff0000;\n'));
      final map = json(result.sourceMap!);
      expect(map['sources'], ['lib/a.scss', 'lib/shared/_colors.scss']);
      expect((map['sourcesContent']! as List)[1], File(path('lib/shared/_colors.scss')).readAsStringSync());
      expect(original(css, result.sourceMap!, '.a {'), ('lib/a.scss', 2, 0));
      expect(original(css, result.sourceMap!, 'color: #ff0000'), ('lib/a.scss', 3, 2));
      // A declaration from a mixin of the partial.
      expect(original(css, result.sourceMap!, 'outline-color'), ('lib/shared/_colors.scss', 2, 2));
      expect(original(css, result.sourceMap!, '.a .b'), ('lib/a.scss', 5, 2));
      expect(map.containsKey('x_google_ignoreList'), isFalse);
    });

    test('minified and mapped', () {
      final c = compiler(StyleOptions(sassPath: '', minify: true, sourceMap: true));
      final result = compileFile(c, 'lib/a.scss');
      expect(result.css, '.a{color:red;outline-color:red}.a .b{margin:0}\n/*! a license */\n');
      expect(original(result.css!, result.sourceMap!, 'color:red'), ('lib/a.scss', 3, 2));
      expect(original(result.css!, result.sourceMap!, '.b{'), ('lib/a.scss', 5, 2));
    });

    test('plain CSS maps to itself; sourcesContent can be left out', () {
      final c = compiler(StyleOptions(sassPath: '', sourceMap: true, sourcesContent: false));
      final result = compileFile(c, 'lib/plain.css');
      final map = json(result.sourceMap!);
      expect(map['sources'], ['lib/plain.css']);
      expect(map.containsKey('sourcesContent'), isFalse);
      expect(original(result.css!, result.sourceMap!, 'color'), ('lib/plain.css', 2, 2));
    });

    test('inline stylesheets are named <containing file>?<id>', () {
      final c = compiler(StyleOptions(sassPath: '', sourceMap: true, inlineStyleLanguage: StyleLanguage.scss));
      final css = c.compileInline('.x {\n  color: red;\n}', containingFile: path('lib/a.dart'), language: StyleLanguage.css, id: 'class=A&order=0');
      expect(json(css.sourceMap!)['sources'], ['lib/a.dart?class=A&order=0']);
      expect(json(css.sourceMap!)['sourcesContent'], ['.x {\n  color: red;\n}']);
      final scss = c.compileInline("@use 'shared/colors';\n.y { color: colors.\$main; }",
          containingFile: path('lib/a.dart'), language: StyleLanguage.scss, id: 'class=A&order=1');
      expect(json(scss.sourceMap!)['sources'], ['lib/a.dart?class=A&order=1', 'lib/shared/_colors.scss']);
      expect(original(scss.css!, scss.sourceMap!, 'color'), ('lib/a.dart?class=A&order=1', 1, 5));
    });

    test('hidden: no maps for component stylesheets, maps for global ones', () {
      final c = compiler(StyleOptions(sassPath: '', sourceMap: true, sourceMapHidden: true));
      expect(c.options.processComponentStyles, isFalse);
      final component = compileFile(c, 'lib/a.scss');
      expect(component.sourceMap, isNull);
      expect(component.css, contains('margin: 0px 0px 0px 0px;'), reason: 'not processed');
      expect(compileFile(c, 'lib/a.scss', global: true).sourceMap, isNotNull);
    });

    test('the map survives ShadowCss (Angular keeps sourceMappingURL comments)', () {
      final c = compiler(StyleOptions(sassPath: '', sourceMap: true));
      final result = compileFile(c, 'lib/a.scss');
      final shimmed = encapsulateStyle('${result.css}${inlineSourceMapComment(result.sourceMap!)}');
      final comment = RegExp(r'/\*# sourceMappingURL=data:application/json;base64,([^ ]+) \*/').firstMatch(shimmed)!;
      final map = utf8.decode(base64.decode(comment[1]!));
      expect(map, result.sourceMap);
      // Development output keeps its lines through ShadowCss.
      expect(original(shimmed, map, 'color: #ff0000'), ('lib/a.scss', 3, 2));
      expect(original(shimmed, map, 'outline-color'), ('lib/shared/_colors.scss', 2, 2));
    });

    test("a CSS file's own map is followed (sourceMappingURL), and recorded as an input", () {
      write('lib/gen.css', '.g {\n  color: red;\n}\n/*# sourceMappingURL=gen.css.map */\n');
      write('lib/gen.css.map', jsonEncode({
        'version': 3,
        'sources': ['src/gen.less'],
        'sourcesContent': ['.g { color: red }'],
        'names': <String>[],
        'mappings': 'AAAA;EAAK',
      }));
      final c = compiler(StyleOptions(sassPath: '', sourceMap: true));
      final result = compileFile(c, 'lib/gen.css');
      expect(json(result.sourceMap!)['sources'], ['lib/src/gen.less']);
      expect(result.inputs, contains(path('lib/gen.css.map')));
      expect(original(result.css!, result.sourceMap!, 'color'), ('lib/src/gen.less', 0, 5));
      expect(result.css, isNot(contains('sourceMappingURL')));
    });

    test('vendor: third-party maps are followed only with sourceMap.vendor; else ignore-listed', () {
      write('node_modules/lib/dist/lib.css', '.v {\n  color: red;\n}\n/*# sourceMappingURL=lib.css.map */\n');
      write('node_modules/lib/dist/lib.css.map', jsonEncode({
        'version': 3,
        'sources': ['../scss/lib.scss'],
        'names': <String>[],
        'mappings': 'AAAA;EACE',
      }));
      final plain = compileFile(compiler(StyleOptions(sassPath: '', sourceMap: true)), 'node_modules/lib/dist/lib.css', global: true);
      expect(json(plain.sourceMap!)['sources'], ['node_modules/lib/dist/lib.css']);
      expect(json(plain.sourceMap!)['x_google_ignoreList'], [0]);
      final vendor = compileFile(compiler(StyleOptions(sassPath: '', sourceMap: true, sourceMapVendor: true)),
          'node_modules/lib/dist/lib.css', global: true);
      expect(json(vendor.sourceMap!)['sources'], ['node_modules/lib/scss/lib.scss']);
      expect(json(vendor.sourceMap!).containsKey('x_google_ignoreList'), isFalse);
    });

    test('stylesheets outside the package root are named packages/<package>/<path>', () {
      final outside = Directory.systemTemp.createTempSync('ngx_styles_pkg_');
      addTearDown(() => outside.deleteSync(recursive: true));
      final dep = outside.resolveSymbolicLinksSync();
      File(p.join(dep, 'lib', '_theme.scss'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('\$accent: blue;\n.theme { color: \$accent; }\n');
      write('lib/t.scss', "@use 'package:dep/theme';\n.t { color: theme.\$accent; }\n");
      final libDir = p.toUri(p.join(dep, 'lib')).toString();
      final c = StylesheetCompiler(
          options: StyleOptions(sassPath: '', sourceMap: true),
          workspaceRoot: root,
          packageResolver: (uri) => Uri.parse('$libDir/${uri.pathSegments.skip(1).join('/')}'),
          packageUrlFor: (uri) => uri.toString().startsWith(libDir)
              ? Uri.parse('package:dep${uri.toString().substring(libDir.length)}')
              : uri);
      final result = compileFile(c, 'lib/t.scss');
      final map = json(result.sourceMap!);
      expect(map['sources'], ['packages/dep/_theme.scss', 'lib/t.scss']);
      expect(map['x_google_ignoreList'], [0]);
      expect(result.sourceMap, isNot(contains(dep)), reason: 'no absolute paths');
    });
  });
}
