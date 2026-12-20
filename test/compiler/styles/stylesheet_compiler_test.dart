// The Sass stylesheet compiler (Angular CLI parity): importers, url()
// rebasing, node_modules / package: / pkg: resolution, include paths,
// diagnostics and caching.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:ngx_next/src/compiler/styles/stylesheet_compiler.dart';
import 'package:ngx_next/src/compiler/styles/url_lexer.dart';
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

  StylesheetCompiler compiler({StyleOptions? options, Uri? Function(Uri)? packages}) =>
      StylesheetCompiler(options: options ?? StyleOptions(sassPath: ''), workspaceRoot: root, packageResolver: packages);

  StylesheetResult compileFile(StylesheetCompiler c, String rel) => c.compileFile(path(rel), File(path(rel)).readAsStringSync());

  String rel(String abs) => p.split(p.relative(abs, from: root)).join('/');

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ngx_styles_test_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('findUrls', () {
    test('finds quoted and unquoted url() values', () {
      const css = 'a { background: url(img/a.png), url( "b c.png" ); b:url(x)'
          " } .c{d: url('e\\'f.png')} .g{h:xurl(nope)}";
      final urls = findUrls(css).toList();
      expect(urls.map((u) => u.value), ['img/a.png', 'b c.png', 'x', "e'f.png"]);
      expect(css.substring(urls[1].start, urls[1].end), '"b c.png"');
      expect(css.substring(urls[0].start, urls[0].end), 'img/a.png');
    });
  });

  group('compileFile', () {
    test('partials, index files, @use with configuration, indented syntax', () {
      write('lib/shared/_vars.scss', r'$primary: blue !default; $gap: 4px;');
      write('lib/shared/mixins/_index.scss', r'@mixin pad($n) { padding: $n * 2; }');
      write('lib/shared/_theme.sass', '.theme\n  color: green\n');
      write('lib/cmp/cmp.scss', r'''
@use '../shared/vars' with ($primary: red);
@use '../shared/mixins';
@use '../shared/theme';
:host { color: vars.$primary; @include mixins.pad(vars.$gap); }
''');
      final c = compiler();
      final r = compileFile(c, 'lib/cmp/cmp.scss');
      expect(r.diagnostics, isEmpty);
      expect(r.css, '.theme {\n  color: green;\n}\n\n:host {\n  color: red;\n  padding: 8px;\n}');
      // The files loaded, and the resolution candidates found missing
      // (creating one could change the resolution).
      expect(r.inputs.map(rel).where((i) => File(path(i)).existsSync()), unorderedEquals([
        'lib/cmp/cmp.scss',
        'lib/shared/_vars.scss',
        'lib/shared/mixins/_index.scss',
        'lib/shared/_theme.sass',
      ]));
      expect(r.inputs.map(rel), containsAll(['lib/shared/vars.scss', 'lib/shared/_mixins.scss', 'lib/shared/mixins/index.scss']));
    });

    test('indented .sass entry', () {
      write('a.sass', '\$c: red\n.a\n  color: \$c\n');
      expect(compileFile(compiler(), 'a.sass').css, '.a {\n  color: red;\n}');
    });

    test('url() in partials of other directories is rebased to the entry', () {
      write('lib/shared/_icons.scss', r'''
$name: 'star.svg';
@mixin icon { background: url(icons/check.png); cursor: url("#{$name}"); }
.abs { a: url(/root.png); b: url(http://x/y.png); c: url(data:image/png;base64,AA); d: url(#frag); e: url(~pkg/x.png); }
.var { a: url($name); }
''');
      write('lib/cmp/cmp.scss', "@use '../shared/icons';\n.x { @include icons.icon; background: url(local.png); }");
      final r = compileFile(compiler(), 'lib/cmp/cmp.scss');
      expect(r.diagnostics, isEmpty);
      final css = r.css!;
      expect(css, contains('url("../shared/icons/check.png")'));
      expect(css, contains('url("../shared/star.svg")'));
      expect(css, contains('url("../shared/star.svg")'));
      expect(css, contains('url(/root.png)'));
      expect(css, contains('url(http://x/y.png)'));
      expect(css, contains('url(data:image/png;base64,AA)'));
      expect(css, contains('url(#frag)'));
      expect(css, contains('url(~pkg/x.png)'));
      expect(css, contains('url(local.png)'), reason: 'the entry itself is not rebased');
    });

    test('node_modules packages: exports conditions, sass main field, deep imports', () {
      write('node_modules/lib-exports/package.json',
          '{"name":"lib-exports","exports":{".":{"sass":"./src/_index.scss","default":"./index.js"},"./theme":{"style":"./css/theme.css"},"./parts/*":{"sass":"./src/parts/_*.scss"}}}');
      write('node_modules/lib-exports/src/_index.scss', '.exports-index { a: b; }');
      write('node_modules/lib-exports/css/theme.css', '.exports-theme { c: d; }');
      write('node_modules/lib-exports/src/parts/_button.scss', '.exports-button { e: f; }');
      write('node_modules/@scope/main/package.json', '{"name":"@scope/main","sass":"scss/main.scss"}');
      write('node_modules/@scope/main/scss/main.scss', '.scoped-main { g: h; }');
      write('node_modules/deep/package.json', '{"name":"deep"}');
      write('node_modules/deep/scss/_mixins.scss', '@mixin deep { i: j; }');
      write('node_modules/deep/scss/forms/_index.scss', '.deep-forms { k: l; }');
      write('lib/a.scss', '''
@use 'lib-exports';
@use 'lib-exports/theme';
@use 'lib-exports/parts/button';
@use '@scope/main';
@use 'pkg:deep/scss/mixins';
@use 'deep/scss/forms';
.a { @include mixins.deep; }
''');
      final r = compileFile(compiler(), 'lib/a.scss');
      expect(r.diagnostics, isEmpty);
      for (final rule in ['exports-index', 'exports-theme', 'exports-button', 'scoped-main', 'deep-forms']) {
        expect(r.css, contains('.$rule'));
      }
      expect(r.css, contains('.a {\n  i: j;\n}'));
      expect(r.inputs.map(rel), contains('node_modules/deep/scss/_mixins.scss'));
    });

    test('node_modules packages: self-references, the browser map, production conditions', () {
      write('node_modules/ui/package.json', jsonEncode({
        'name': 'ui',
        'sass': 'main.scss',
        'exports': {
          '.': './main.scss',
          './sizes': {'production': './src/_small.scss', 'development': './src/_big.scss'},
        },
        'browser': {'./src/_node.scss': './src/_browser.scss', 'fonts': 'web-fonts'},
      }));
      write('node_modules/ui/main.scss', '''
@use 'ui/sizes';
@use './src/_node.scss';
@use 'fonts';
.ui { width: sizes.\$size; }
''');
      write('node_modules/ui/src/_small.scss', r'$size: 1px;');
      write('node_modules/ui/src/_big.scss', r'$size: 2px;');
      write('node_modules/ui/src/_browser.scss', '.browser { a: b; }');
      write('node_modules/fonts/package.json', '{"sass":"fonts.scss"}');
      write('node_modules/fonts/fonts.scss', '.fonts { a: b; }');
      write('node_modules/web-fonts/package.json', '{"sass":"fonts.scss"}');
      write('node_modules/web-fonts/fonts.scss', '.web-fonts { a: b; }');
      write('lib/a.scss', "@use 'ui';");
      final r = compileFile(compiler(), 'lib/a.scss');
      expect(r.diagnostics, isEmpty);
      expect(RegExp(r'^\.(\S+)', multiLine: true).allMatches(r.css!).map((m) => m[1]), ['browser', 'web-fonts', 'ui']);
      expect(r.css, contains('width: 2px'));
      final production = compileFile(compiler(options: StyleOptions(sassPath: '', minify: true)), 'lib/a.scss');
      expect(production.css, contains('width:1px'));
    });

    test('the tilde prefix is not supported (removed in the application builder)', () {
      write('node_modules/deep/package.json', '{"name":"deep"}');
      write('node_modules/deep/_x.scss', '');
      write('a.scss', "@use '~deep/x';");
      final r = compileFile(compiler(), 'a.scss');
      expect(r.failed, isTrue);
      expect(r.diagnostics.single.message, "Can't find stylesheet to import.");
    });

    test('Dart package: URLs resolve through the package resolver', () {
      write('pkgs/ui/lib/styles/_colors.scss', r'$accent: purple;');
      write('a.scss', "@use 'package:ui/styles/colors';\n.a { color: colors.\$accent; }");
      final c = compiler(packages: (u) => u.pathSegments.first == 'ui'
          ? Uri.directory(path('pkgs/ui/lib')).resolve(u.pathSegments.skip(1).join('/'))
          : null);
      final r = compileFile(c, 'a.scss');
      expect(r.diagnostics, isEmpty);
      expect(r.css, '.a {\n  color: purple;\n}');
    });

    test('include paths (relative to the workspace root)', () {
      write('styles/_tokens.scss', r'$size: 3px;');
      write('lib/a.scss', "@use 'tokens';\n.a { width: tokens.\$size; }");
      final c = compiler(options: StyleOptions(includePaths: ['styles'], sassPath: ''));
      expect(compileFile(c, 'lib/a.scss').css, '.a {\n  width: 3px;\n}');
      expect(compileFile(compiler(), 'lib/a.scss').failed, isTrue);
    });

    test('errors are located in the file that contains them', () {
      write('lib/_broken.scss', '.b {\n  color: \$missing;\n}\n');
      write('lib/a.scss', "@use 'broken';\n");
      final r = compileFile(compiler(), 'lib/a.scss');
      expect(r.failed, isTrue);
      final d = r.diagnostics.single;
      expect(d.isError, isTrue);
      expect(d.message, 'Undefined variable.');
      expect(rel(d.path!), 'lib/_broken.scss');
      expect(d.location(), (line: 2, column: 10));
      expect(r.inputs.map(rel), containsAll(['lib/a.scss', 'lib/_broken.scss']));
    });

    test('a missing import reports its candidates as inputs', () {
      write('lib/a.scss', "@use 'later';\n");
      final r = compileFile(compiler(), 'lib/a.scss');
      expect(r.failed, isTrue);
      expect(r.diagnostics.single.location(), (line: 1, column: 1));
      expect(r.inputs.map(rel), containsAll(['lib/_later.scss', 'lib/later.scss', 'lib/later/_index.scss']));
    });

    test('every file access goes through readFile (an in-memory file system)', () {
      final files = {
        '/ws/lib/a.scss': "@use 'shared/vars';\n@use 'dep';\n@use 'more/sub';\n.a { color: vars.\$c; }\n",
        '/ws/lib/shared/_vars.scss': r'$c: red;',
        '/ws/node_modules/dep/package.json': '{"name":"dep","exports":{".":{"sass":"./_index.scss"}}}',
        '/ws/node_modules/dep/_index.scss': '.dep { a: b; }',
        '/ws/node_modules/more/package.json': '{"name":"more"}',
        '/ws/node_modules/more/_sub.scss': '.sub { c: d; }',
      };
      String norm(String path) => path.replaceAll(r'\', '/');
      final reads = <String>[];
      final c = StylesheetCompiler(
          options: StyleOptions(sassPath: ''),
          workspaceRoot: p.absolute('/ws'),
          readFile: (path) {
            reads.add(norm(path));
            return files[norm(path).replaceFirst(RegExp('^[A-Za-z]:'), '')];
          },
          realPath: (path) => path);
      final entry = p.absolute('/ws/lib/a.scss');
      final r = c.compileFile(entry, files['/ws/lib/a.scss']!);
      expect(r.diagnostics, isEmpty);
      expect(r.css, '.dep {\n  a: b;\n}\n\n.sub {\n  c: d;\n}\n\n.a {\n  color: red;\n}');
      String unroot(String path) => norm(path).replaceFirst(RegExp('^[A-Za-z]:'), '');
      final inputs = r.inputs.map(unroot).toSet();
      // Loaded stylesheets, package.json files read to resolve modules, and
      // missing candidates (a partial created next to the entry would shadow
      // the package).
      expect(inputs, containsAll([
        '/ws/lib/a.scss',
        '/ws/lib/shared/_vars.scss',
        '/ws/node_modules/dep/package.json',
        '/ws/node_modules/dep/_index.scss',
        '/ws/node_modules/more/package.json',
        '/ws/node_modules/more/_sub.scss',
        '/ws/lib/_dep.scss',
        '/ws/lib/dep/_index.scss',
      ]));
      expect(inputs.where(files.containsKey), hasLength(files.length));
      // Every probe is a read (memoized within a build).
      expect(reads.toSet().length, reads.length);
      expect(reads.map(unroot), containsAll(inputs));
    });

    test('warnings: @warn, @debug, deprecations; quietDeps for modules; silenced deprecations', () {
      write('node_modules/dep/package.json', '{"name":"dep","sass":"_index.scss"}');
      write('node_modules/dep/_index.scss', '@import "inner";\n');
      write('node_modules/dep/_inner.scss', '.inner { a: b; }');
      write('lib/_old.scss', '.old { c: d; }');
      write('lib/a.scss', '@use "dep";\n@import "old";\n@warn "careful";\n@debug "value";\n');
      final r = compileFile(compiler(), 'lib/a.scss');
      expect(r.failed, isFalse);
      final messages = [for (final d in r.diagnostics) '${d.location().line}: ${d.message.split('\n').first}'];
      expect(messages, [
        startsWith('2: Deprecation [import]: Sass @import rules are deprecated'),
        '3: careful',
        '4: DEBUG: value',
      ]);
      expect(r.diagnostics.every((d) => !d.isError && rel(d.path!) == 'lib/a.scss'), isTrue);

      final quiet = compileFile(compiler(options: StyleOptions(silenceDeprecations: ['import'], sassPath: '')), 'lib/a.scss');
      expect(quiet.diagnostics.map((d) => d.message), ['careful', 'DEBUG: value']);

      final fatal = compileFile(compiler(options: StyleOptions(fatalDeprecations: ['import'], sassPath: '')), 'lib/a.scss');
      expect(fatal.failed, isTrue);
    });

    test('unknown deprecation ids are rejected', () {
      expect(() => StyleOptions(silenceDeprecations: ['nope']), throwsFormatException);
    });

    test('.less is reported as unsupported', () {
      write('a.less', '@c: red;');
      final r = compileFile(compiler(), 'a.less');
      expect(r.failed, isTrue);
      expect(r.diagnostics.single.message, contains('Less stylesheets are not supported'));
    });
  });

  group('compileInline', () {
    test('resolves relative loads against the containing file, locates errors in the source', () {
      write('lib/_vars.scss', r'$c: teal;');
      final c = compiler();
      final ok = c.compileInline("@use 'vars';\n.a { color: vars.\$c; }",
          containingFile: path('lib/cmp.dart'), language: StyleLanguage.scss, id: 'Cmp#0');
      expect(ok.css, '.a {\n  color: teal;\n}');
      expect(ok.inputs.map(rel), contains('lib/_vars.scss'));
      expect(ok.inputs.map(rel), isNot(contains('lib/cmp.dart')), reason: 'the Dart file is not an input');

      const source = '.a {\n  color: \$nope;\n}';
      final bad = c.compileInline(source, containingFile: path('lib/cmp.dart'), language: StyleLanguage.scss, id: 'Cmp#1');
      final d = bad.diagnostics.single;
      expect(d.inSource, isTrue);
      expect(source.substring(d.offset, d.end), r'$nope');

      final sass = c.compileInline('.a\n  b: c\n',
          containingFile: path('lib/cmp.dart'), language: StyleLanguage.sass, id: 'Cmp#2');
      expect(sass.css, '.a {\n  b: c;\n}');
    });
  });

  group('caching', () {
    test('unchanged stylesheets are not recompiled; a partial change recompiles', () {
      write('lib/_vars.scss', r'$c: red;');
      write('lib/a.scss', "@use 'vars';\n.a { color: vars.\$c; }");
      write('lib/b.scss', "@use 'vars';\n.b { color: vars.\$c; }");
      final c = compiler();
      c.beginBuild();
      compileFile(c, 'lib/a.scss');
      compileFile(c, 'lib/b.scss');
      expect(c.compilations, 2);
      c.beginBuild();
      compileFile(c, 'lib/a.scss');
      compileFile(c, 'lib/b.scss');
      expect(c.compilations, 2, reason: 'cache hits');
      write('lib/_vars.scss', r'$c: blue;');
      c.beginBuild();
      expect(compileFile(c, 'lib/a.scss').css, contains('blue'));
      expect(c.compilations, 3);
    });

    test('creating a missing partial invalidates the failed result', () {
      write('lib/a.scss', "@use 'later';\n");
      final c = compiler();
      c.beginBuild();
      expect(compileFile(c, 'lib/a.scss').failed, isTrue);
      write('lib/_later.scss', '.later { a: b; }');
      c.beginBuild();
      expect(compileFile(c, 'lib/a.scss').css, '.later {\n  a: b;\n}');
    });
  });
}
