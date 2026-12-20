// Less stylesheets in the stylesheet compiler (Angular CLI parity): the
// resolution of imports, url(), diagnostics, source maps, the files recorded
// for incremental builds, and caching. The language itself is tested in
// test/third_party/less/.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:ngx_next/src/compiler/styles/style_resources.dart';
import 'package:ngx_next/src/compiler/styles/stylesheet_compiler.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root;

  String path(String rel) => p.join(root, p.joinAll(rel.split('/')));
  String rel(String abs) => p.split(p.relative(abs, from: root)).join('/');
  void write(String rel, String contents) => File(path(rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(contents);

  StylesheetCompiler compiler({StyleOptions? options, StyleResourceOutput? resources}) => StylesheetCompiler(
      options: options ?? StyleOptions(sassPath: ''),
      workspaceRoot: root,
      packageResolver: (uri) => uri.pathSegments.first == 'ui'
          ? p.toUri(path('packages/ui/lib/${uri.pathSegments.skip(1).join('/')}'))
          : null,
      resources: resources);

  StylesheetResult compile(StylesheetCompiler c, String rel, {bool global = false}) =>
      c.compileFile(path(rel), File(path(rel)).readAsStringSync(), global: global);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ngx_less_test_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('imports', () {
    test('relative files, with and without extension, and import options', () {
      write('lib/shared/vars.less', '@primary: red; @gap: 4px;');
      write('lib/shared/mixins.less', '.pad(@n) { padding: @n * 2; } .unused { a: b }');
      write('lib/shared/plain.css', '.plain { c: d }');
      write('lib/cmp/cmp.less', '''
@import '../shared/vars';
@import (reference) '../shared/mixins.less';
@import (inline) '../shared/plain.css';
:host { color: @primary; .pad(@gap); &:hover { color: darken(@primary, 10%); } }
''');
      final r = compile(compiler(), 'lib/cmp/cmp.less');
      expect(r.diagnostics, isEmpty);
      expect(r.css, '.plain { c: d }\n:host {\n  color: red;\n  padding: 8px;\n}\n:host:hover {\n  color: #cc0000;\n}\n');
      expect(r.inputs.map(rel),
          containsAll(['lib/cmp/cmp.less', 'lib/shared/vars.less', 'lib/shared/mixins.less', 'lib/shared/plain.css']));
    });

    test('include paths', () {
      write('styles/theme/vars.less', '@c: teal;');
      write('lib/a.less', "@import 'theme/vars'; .a { color: @c }");
      expect(compile(compiler(), 'lib/a.less').failed, isTrue);
      final c = compiler(options: StyleOptions(includePaths: ['styles'], sassPath: ''));
      expect(compile(c, 'lib/a.less').css, '.a {\n  color: teal;\n}\n');
    });

    test('node_modules packages: files, the less condition, the style field', () {
      write('node_modules/files/less/mixins.less', '.m() { m: files }');
      write('node_modules/conditions/package.json', '{"exports":{"./theme":{"less":"./src/theme.less","default":"./theme.js"}}}');
      write('node_modules/conditions/src/theme.less', '@theme: conditions;');
      write('node_modules/field/package.json', '{"style":"dist/field.css","main":"index.js"}');
      write('node_modules/field/dist/field.css', '.field { a: b }');
      write('lib/a.less', """
@import 'files/less/mixins';
@import 'conditions/theme';
@import (less) 'field';
.a { .m(); theme: @theme }
""");
      final r = compile(compiler(), 'lib/a.less');
      expect(r.diagnostics, isEmpty);
      expect(r.css, '.field {\n  a: b;\n}\n.a {\n  m: files;\n  theme: conditions;\n}\n');
    });

    test('Dart package: URLs', () {
      write('packages/ui/lib/theme.less', "@import 'colors'; .ui { color: @c }");
      write('packages/ui/lib/colors.less', '@c: navy;');
      write('lib/a.less', "@import 'package:ui/theme'; @import 'package:ui/colors.less';");
      final r = compile(compiler(), 'lib/a.less');
      expect(r.diagnostics, isEmpty);
      expect(r.css, '.ui {\n  color: navy;\n}\n');
    });

    test('a Less file imported from CSS is compiled', () {
      write('lib/theme.less', '@c: red; .t { .n { color: @c } }');
      write('lib/a.css', '@import "theme.less"; .a { b: c }');
      final r = compile(compiler(resources: const StyleResourceOutput.inline()), 'lib/a.css');
      expect(r.diagnostics, isEmpty);
      expect(r.css, '/* lib/theme.less */\n.t .n {\n  color: red;\n}\n\n/* lib/a.css */\n.a {\n  b: c;\n}\n');
      expect(r.inputs.map(rel), contains('lib/theme.less'));
    });

    test('the CSS imports Less leaves are bundled', () {
      write('lib/base.css', '.base { a: b }');
      write('lib/a.less', "@import 'base.css'; .a { c: d }");
      final r = compile(compiler(resources: const StyleResourceOutput.inline()), 'lib/a.less');
      expect(r.diagnostics, isEmpty);
      expect(r.css, '/* lib/base.css */\n.base {\n  a: b;\n}\n\n/* lib/a.less */\n.a {\n  c: d;\n}\n');
    });
  });

  group('url()', () {
    test('of imported files is relative to the entry', () {
      write('lib/shared/icons.less', ".icon() { a: url(img/x.png); b: url('y.png'); c: url(/r.png); d: url(http://h/z.png) }");
      write('lib/cmp/a.less', "@import '../shared/icons'; .a { .icon(); e: url(local.png); f: url(./local.png) }");
      expect(compile(compiler(), 'lib/cmp/a.less').css, '''
.a {
  a: url(../shared/img/x.png);
  b: url('../shared/y.png');
  c: url(/r.png);
  d: url(http://h/z.png);
  e: url(local.png);
  f: url(./local.png);
}
''');
    });

    test('files are copied to the media directory or embedded', () {
      write('web/index.html', '');
      write('lib/shared/img/x.svg', '<svg/>');
      write('lib/shared/icons.less', '.icon { background: url(img/x.svg) }');
      write('lib/cmp/a.less', "@import '../shared/icons';");
      final copied = compile(compiler(resources: StyleResourceOutput.media(path('web'))), 'lib/cmp/a.less');
      expect(copied.diagnostics, isEmpty);
      expect(copied.css, contains('media/x-YOVI65JH.svg'));
      expect(copied.media.map((name, file) => MapEntry(name, rel(file))), {'x-YOVI65JH.svg': 'lib/shared/img/x.svg'});
      expect(copied.inputs.map(rel), contains('lib/shared/img/x.svg'));
      final inline = compile(compiler(resources: const StyleResourceOutput.inline()), 'lib/cmp/a.less');
      expect(inline.css, contains('data:image/svg+xml,<svg/>'));
    });

    test('a missing file is reported', () {
      write('web/index.html', '');
      write('lib/a.less', '.a {\n  b: url(nope.png);\n}');
      final r = compile(compiler(resources: StyleResourceOutput.media(path('web'))), 'lib/a.less');
      expect(r.diagnostics.single.message, contains('nope.png'));
      expect(r.inputs.map(rel), contains('lib/nope.png'));
    });

    test('data-uri() and image-size() read files, which are inputs', () {
      write('lib/img/x.svg', '<svg/>');
      write('lib/a.less', ".a { b: data-uri('img/x.svg') }");
      final c = compiler();
      final r = compile(c, 'lib/a.less');
      expect(r.css, ".a {\n  b: url(\"data:image/svg+xml,%3Csvg%2F%3E\");\n}\n");
      expect(r.inputs.map(rel), contains('lib/img/x.svg'));
      write('lib/img/x.svg', '<svg></svg>');
      c.beginBuild();
      expect(compile(c, 'lib/a.less').css, contains('%3Csvg%3E%3C%2Fsvg%3E'));
    });
  });

  group('diagnostics', () {
    String describe(StylesheetDiagnostic d) {
      final loc = d.location();
      return '${d.path == null ? 'source' : rel(d.path!)}:${loc.line}:${loc.column} '
          '${d.isError ? 'error' : 'warning'}: ${d.message}';
    }

    test('errors are at their file, line and column', () {
      write('lib/a.less', '.a {\n  color: @nope;\n}');
      write('lib/b.less', "@import 'parts/c';");
      write('lib/parts/c.less', '\n.c {\n  .missing();\n}');
      write('lib/d.less', '.d {\n  color: red;\n');
      write('lib/e.less', "\n@import 'gone';");
      write('lib/f.less', "@import 'd';");
      final c = compiler();
      String error(String file) => describe(compile(c, file).diagnostics.single);
      expect(error('lib/a.less'), 'lib/a.less:2:10 error: variable @nope is undefined');
      expect(error('lib/b.less'), 'lib/parts/c.less:3:3 error: .missing is undefined');
      expect(error('lib/d.less'), 'lib/d.less:3:1 error: Unrecognised input. Possibly missing something');
      expect(error('lib/e.less'), startsWith("lib/e.less:2:1 error: 'gone' wasn't found. Tried - "));
      expect(error('lib/f.less'), 'lib/d.less:3:1 error: Unrecognised input. Possibly missing something');
    });

    test('errors of inline styles are in the source', () {
      write('lib/vars.less', '@c: red;');
      const source = "@import 'vars';\n.a {\n  color: @c;\n  width: @nope;\n}";
      final c = compiler();
      StylesheetResult inline(String source, String id) =>
          c.compileInline(source, containingFile: path('lib/cmp.dart'), language: StyleLanguage.less, id: id);
      final bad = inline(source, 'Cmp#0');
      final d = bad.diagnostics.single;
      expect((d.inSource, d.offset, d.message), (true, source.indexOf('@nope'), 'variable @nope is undefined'));
      final ok = inline(source.replaceFirst('@nope', '1px'), 'Cmp#1');
      expect(ok.css, '.a {\n  color: red;\n  width: 1px;\n}\n');
      expect(ok.inputs.map(rel), contains('lib/vars.less'));
      expect(ok.inputs.map(rel), isNot(contains('lib/cmp.dart')), reason: 'the Dart file is not an input');
    });

    test('what needs JavaScript is an error that says so', () {
      write('lib/a.less', '\n@plugin "my-plugin";');
      write('lib/b.less', '.b { width: `1 + 1`; }');
      final c = compiler();
      expect(describe(compile(c, 'lib/a.less').diagnostics.single),
          allOf(startsWith('lib/a.less:2:1 error: @plugin is not supported'), contains('JavaScript')));
      expect(compile(c, 'lib/b.less').diagnostics.single.message, contains('Inline JavaScript is not enabled'));
    });

    test('runaway recursion is an error', () {
      write('lib/a.less', '.m(@n) {\n  .m(@n + 1);\n}\n.a { .m(1); }');
      final r = compile(compiler(), 'lib/a.less');
      expect(r.failed, isTrue);
      expect(describe(r.diagnostics.single), contains('Maximum call stack size exceeded'));
      expect(r.diagnostics.single.location().line, anyOf(2, 4));
    });
  });

  group('incremental builds', () {
    test('a result is reused until a file it read changes', () {
      write('lib/vars.less', '@c: red;');
      write('lib/a.less', "@import 'vars'; .a { color: @c }");
      final c = compiler();
      expect(compile(c, 'lib/a.less').css, contains('red'));
      c.beginBuild();
      expect(compile(c, 'lib/a.less').css, contains('red'));
      expect(c.compilations, 1);
      write('lib/vars.less', '@c: blue;');
      c.beginBuild();
      expect(compile(c, 'lib/a.less').css, contains('blue'));
      expect(c.compilations, 2);
    });

    test('creating a file that was looked for recompiles', () {
      write('styles/vars.less', '@c: red;');
      write('lib/a.less', "@import 'vars'; .a { color: @c }");
      final c = compiler(options: StyleOptions(includePaths: ['styles'], sassPath: ''));
      final r = compile(c, 'lib/a.less');
      expect(r.inputs.map(rel), containsAll(['lib/vars.less', 'styles/vars.less']));
      write('lib/vars.less', '@c: green;');
      c.beginBuild();
      expect(compile(c, 'lib/a.less').css, contains('green'));
    });

    test('a failed import is fixed by creating the file', () {
      write('lib/a.less', "@import 'later'; .a { color: @c }");
      final c = compiler();
      final failed = compile(c, 'lib/a.less');
      expect(failed.failed, isTrue);
      expect(failed.inputs.map(rel), contains('lib/later.less'));
      write('lib/later.less', '@c: red;');
      c.beginBuild();
      expect(compile(c, 'lib/a.less').css, '.a {\n  color: red;\n}\n');
    });
  });

  group('processing', () {
    test('the source map has the Less files', () {
      write('lib/vars.less', '.m() {\n  color: red;\n}');
      write('lib/a.less', "@import 'vars';\n\n.a {\n  .m();\n  b: url(x.png);\n}");
      final r = compile(compiler(options: StyleOptions(sassPath: '', sourceMap: true)), 'lib/a.less', global: true);
      expect(r.diagnostics, isEmpty);
      final map = jsonDecode(r.sourceMap!) as Map;
      expect(map['sources'], ['lib/a.less', 'lib/vars.less']);
      expect(map['sourcesContent'],
          [File(path('lib/a.less')).readAsStringSync(), File(path('lib/vars.less')).readAsStringSync()]);
    });

    test('minified', () {
      write('lib/a.less', '// silent\n@c: #ff0000; .a { .b { color: @c; margin: 0px 0px } }');
      final r = compile(compiler(options: StyleOptions(sassPath: '', minify: true)), 'lib/a.less');
      expect(r.css!.trim(), '.a .b{color:red;margin:0}');
    });
  });
}
