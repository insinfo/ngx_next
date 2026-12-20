// The files referenced by `url()` in stylesheets. The names and the CSS are
// the ones of esbuild 0.28.2 (`--asset-names=media/[name]-[hash]`, `file`
// and `dataurl` loaders).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:ngx_next/src/compiler/styles/style_resources.dart';
import 'package:ngx_next/src/compiler/styles/stylesheet_compiler.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('assetHash is the hash of esbuild', () {
    const expected = {
      0: '55DNWN2R',
      3: 'K3TJK5RS',
      4: 'YYGRLMPD',
      8: 'HWS4PKRG',
      31: 'JJ2PHIND',
      32: 'RVL5NJDH',
      33: 'MLE72IPN',
      100: '56QK2LJ6',
    };
    expected.forEach((n, hash) {
      final bytes = Uint8List.fromList([for (var i = 0; i < n; i++) (i * 31 + 7) & 255]);
      expect(assetHash(bytes), hash, reason: '$n bytes');
      // Not aligned in its buffer.
      expect(assetHash(Uint8List.sublistView(Uint8List.fromList([1, ...bytes]), 1)), hash);
    });
    expect(xxHash64(ascii.encode('abc')), 0x44BC2CF5AD770999);
  });

  test('names of media files', () {
    expect(mediaFileName('/x/icon.svg', utf8.encode('<svg/>')), 'icon-YOVI65JH.svg');
    expect(mediaFileName('/x/font.min.woff2', utf8.encode('woff2')), 'font.min-3KIEXZKG.woff2');
    expect(hashOfMediaFileName('font.min-3KIEXZKG.woff2'), '3KIEXZKG');
    expect(hashOfMediaFileName('LICENSE-3KIEXZKG'), '3KIEXZKG');
    expect(hashOfMediaFileName('icon.svg'), isNull);
    expect(hashOfMediaFileName('my-icon.svg'), isNull);
  });

  test('dataUrl is the shortest form', () {
    expect(dataUrl('a.svg', utf8.encode('<p fill="#f00" d="0%20 0%"/>\n ')),
        'data:image/svg+xml,<p fill="%23f00" d="0%2520 0%"/>%0A%20');
    expect(dataUrl('a.PNG', Uint8List.fromList([0x89, 0x50, 0x4E])), 'data:image/png;base64,iVBO');
    expect(dataUrl('a.xyz', Uint8List(0)), 'data:application/octet-stream,');
  });

  group('url()', () {
    late Directory tmp;
    late String root;

    String path(String rel) => p.join(root, p.joinAll(rel.split('/')));
    void write(String rel, String contents) => File(path(rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(contents);

    StylesheetCompiler compiler({bool library = false, StyleOptions? options}) => StylesheetCompiler(
        options: options ?? StyleOptions(sassPath: ''),
        workspaceRoot: root,
        packageResolver: (uri) => uri.pathSegments.first == 'ui'
            ? p.toUri(path('packages/ui/lib/${uri.pathSegments.skip(1).join('/')}'))
            : null,
        resources: library ? const StyleResourceOutput.inline() : StyleResourceOutput.media(path('web')));

    StylesheetResult compile(StylesheetCompiler c, String rel, {bool global = false}) =>
        c.compileFile(path(rel), File(path(rel)).readAsStringSync(), global: global);

    Map<String, String> media(StylesheetResult r) =>
        {for (final e in r.media.entries) e.key: p.split(p.relative(e.value, from: root)).join('/')};

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('ngx_style_resources_');
      root = tmp.resolveSymbolicLinksSync();
      write('lib/app/img/icon.svg', '<svg/>');
      write('lib/app/a.png', 'png');
      write('web/assets/bg.png', 'bg');
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('a file outside of web/ goes to the media directory', () {
      write('lib/app/a.css', """
.a { background: url(img/icon.svg#x) no-repeat, url( "./a.png" ) }
.b { --v: url('a.png?v=1'); color: red } /* url(a.png) */
""");
      final r = compile(compiler(), 'lib/app/a.css');
      expect(r.css, """
.a { background: url("./media/icon-YOVI65JH.svg#x") no-repeat, url("./media/a-PVIPRHR2.png") }
.b { --v: url("./media/a-PVIPRHR2.png?v=1"); color: red } /* url(a.png) */
""");
      expect(r.diagnostics, isEmpty);
      expect(media(r), {'icon-YOVI65JH.svg': 'lib/app/img/icon.svg', 'a-PVIPRHR2.png': 'lib/app/a.png'});
      expect(r.inputs, containsAll([path('lib/app/a.css'), path('lib/app/a.png'), path('lib/app/img/icon.svg')]));
    });

    test('a file of web/ is published already', () {
      write('lib/app/a.css', '.a { background: url(../../web/assets/bg.png#x) }');
      expect(compile(compiler(), 'lib/app/a.css').css, '.a { background: url("./assets/bg.png#x") }');
      // Relative to the document, as it is at runtime.
      write('lib/app/b.css', '.a { background: url(assets/bg.png?1) }');
      final b = compile(compiler(), 'lib/app/b.css');
      expect((b.css, b.media.length, b.diagnostics.length), ('.a { background: url(assets/bg.png?1) }', 0, 0));
      write('web/c.css', '.a { background: url(assets/bg.png) }');
      expect(compile(compiler(), 'web/c.css').css, '.a { background: url(assets/bg.png) }');
    });

    test('a global stylesheet refers to files relative to its CSS file', () {
      write('web/css/site.scss', '''
.a { background: url('../assets/bg.png'); }
.b { background: url('../../lib/app/a.png'); }
''');
      final r = compile(compiler(), 'web/css/site.scss', global: true);
      expect(r.css, contains('url("../assets/bg.png")'));
      expect(r.css, contains('url("../media/a-PVIPRHR2.png")'));
      expect(media(r), {'a-PVIPRHR2.png': 'lib/app/a.png'});
    });

    test('URLs that do not name a file are left as they are', () {
      const css = '''
@import url("theme.css");
@namespace svg url(http://www.w3.org/2000/svg);
.a { a: url(/root.png); b: url(//x/y.png); c: url(data:image/png;base64,AA); d: url(#frag); e: url(); f: url(blob:x) }
''';
      write('lib/app/a.css', css);
      write('lib/app/theme.css', 'a{}');
      final r = compile(compiler(), 'lib/app/a.css');
      expect(r.css, css);
      expect(r.media, isEmpty);
      expect(r.diagnostics, isEmpty);
    });

    test('a file that does not exist is reported', () {
      write('lib/app/a.css', '.a { color: red;\n  background: url(nope.png) }');
      final c = compiler();
      final r = compile(c, 'lib/app/a.css');
      expect(r.css, '.a { color: red;\n  background: url(nope.png) }');
      expect('${r.diagnostics.single}', startsWith('${path('lib/app/a.css')}:2:15: warning: Could not resolve "nope.png"'));
      // It is found once it exists.
      expect(r.inputs, contains(path('lib/app/nope.png')));
      write('lib/app/nope.png', 'png');
      c.beginBuild();
      final found = compile(c, 'lib/app/a.css');
      expect(found.css, contains('nope-PVIPRHR2.png'));
      expect(found.diagnostics, isEmpty);
      // And has another name when it changes.
      write('lib/app/nope.png', 'woff2');
      c.beginBuild();
      expect(compile(c, 'lib/app/a.css').css, contains('nope-3KIEXZKG.png'));
      c.beginBuild();
      final processed = c.compilations;
      compile(c, 'lib/app/a.css');
      expect(c.compilations, processed);
    });

    test('files of Dart and npm packages', () {
      write('packages/ui/lib/logo.png', 'png');
      write('node_modules/icons/package.json', '{"name": "icons"}');
      write('node_modules/icons/font/i.woff2', 'woff2');
      write('lib/app/a.css', '''
.a { background: url(package:ui/logo.png); src: url("icons/font/i.woff2?#iefix") format("woff2"); }
.b { background: url(packages/ui/logo.png); mask: url(~icons/font/i.woff2) }
''');
      final r = compile(compiler(), 'lib/app/a.css');
      expect(r.css, '''
.a { background: url("./media/logo-PVIPRHR2.png"); src: url("./media/i-3KIEXZKG.woff2?#iefix") format("woff2"); }
.b { background: url(packages/ui/logo.png); mask: url(~icons/font/i.woff2) }
''');
      expect(r.diagnostics.single.message, contains('You can remove the tilde'));
    });

    test('URLs of Sass partials of other directories', () {
      write('node_modules/icons/package.json', '{"name": "icons"}');
      write('node_modules/icons/font/i.woff2', 'woff2');
      write('lib/shared/star.svg', '<svg/>');
      write('lib/shared/_icons.scss', r'''
$base: '/static'; $name: 'star.svg';
@import url(other.css);
@mixin icon { a: url(star.svg); b: url("#{$name}"); c: url($name); d: url("#{$base}/x.png"); e: url(nope.png); }
@mixin font { src: url('icons/font/i.woff2'); }
''');
      write('lib/app/a.scss', "@use '../shared/icons';\n.x { @include icons.icon; @include icons.font; f: url(a.png); }");
      for (final map in [false, true]) {
        final r = compile(compiler(options: StyleOptions(sassPath: '', sourceMap: map)), 'lib/app/a.scss');
        expect(r.css, isNot(contains('file:')));
        expect(r.css, contains('a: url("./media/star-YOVI65JH.svg");'));
        expect(r.css, contains('b: url("./media/star-YOVI65JH.svg");'));
        expect(r.css, contains('c: url("./media/star-YOVI65JH.svg");'));
        expect(r.css, contains('d: url("/static/x.png");'));
        expect(r.css, contains('e: url("../shared/nope.png");'));
        expect(r.css, contains('src: url("./media/i-3KIEXZKG.woff2");'));
        expect(r.css, contains('f: url("./media/a-PVIPRHR2.png");'));
        expect(r.diagnostics.single.message, startsWith('Could not resolve "nope.png"'));
        expect(r.sourceMap ?? '', isNot(contains('||file:')));
      }
    });

    test('are the same in a minified stylesheet', () {
      write('lib/app/a.css', ".a { background: url('a.png') }\n.b { background: url('/x y.png') }");
      final r = compile(compiler(options: StyleOptions(sassPath: '', minify: true)), 'lib/app/a.css');
      expect(r.css, '.a{background:url("./media/a-PVIPRHR2.png")}.b{background:url(/x\\ y.png)}\n');
      expect(media(r), {'a-PVIPRHR2.png': 'lib/app/a.png'});
    });

    test('inline styles are relative to the Dart file', () {
      final r = compiler().compileInline('a { b: url(a.png) url(c.png) }',
          containingFile: path('lib/app/app.dart'), language: StyleLanguage.css, id: 'x');
      expect(r.css, 'a { b: url("./media/a-PVIPRHR2.png") url(c.png) }');
      final d = r.diagnostics.single;
      expect((d.inSource, d.offset, d.end), (true, 18, 28));
    });

    test('a library embeds the files', () {
      write('lib/app/a.css', '.a { background: url(img/icon.svg#x), url(a.png?y) }');
      final r = compile(compiler(library: true), 'lib/app/a.css');
      expect(r.css, '.a { background: url("data:image/svg+xml,<svg/>#x"), url("data:image/png,png") }');
      expect(r.media, isEmpty);
    });

    test('a linked stylesheet keeps its URLs', () {
      write('lib/shared/_icons.scss', '.b { a: url(star.svg); }');
      write('lib/app/a.scss', "@import '../shared/icons';\n.a { b: url(a.png) }");
      final r = compiler().compileFile(path('lib/app/a.scss'), File(path('lib/app/a.scss')).readAsStringSync(), linked: true);
      expect(r.css, contains('url(a.png)'));
      expect(r.css, contains('url("../shared/star.svg")'));
      expect(r.media, isEmpty);
    });
  });
}
