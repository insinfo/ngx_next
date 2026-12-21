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

    test('the application output: deployUrl, mediaOutputDirectory and mediaHashing', () {
      write('lib/app/a.css', '.a { background: url(a.png?v=1), url(../../web/assets/bg.png#x) }');
      final options = StyleOptions(sassPath: '', deployUrl: 'https://cdn.example.com/', mediaOutputDirectory: 'static');
      final r = compile(compiler(options: options), 'lib/app/a.css');
      expect(r.css,
          '.a { background: url("https://cdn.example.com/static/a-PVIPRHR2.png?v=1"), url("https://cdn.example.com/assets/bg.png#x") }');
      // web/media/ always has the file under its hashed name.
      expect(media(r), {'a-PVIPRHR2.png': 'lib/app/a.png'});
      final plain = compile(compiler(options: StyleOptions(sassPath: '', mediaHashing: false)), 'lib/app/a.css');
      expect(plain.css, '.a { background: url("./media/a.png?v=1"), url("./assets/bg.png#x") }');
      expect(media(plain), {'a-PVIPRHR2.png': 'lib/app/a.png'});
      write('web/css/site.scss', ".b { background: url('../../lib/app/a.png'); }");
      expect(compile(compiler(options: options), 'web/css/site.scss', global: true).css,
          contains('url("https://cdn.example.com/static/a-PVIPRHR2.png")'));
      // Only the options that are set change the cache key.
      expect(StyleOptions(sassPath: '').cacheKey, isNot(contains('deployUrl')));
      expect(StyleOptions(sassPath: '').cacheKey, isNot(contains('media')));
      expect(options.cacheKey, contains('"deployUrl":"https://cdn.example.com/"'));
      expect(unhashedMediaFileName('a-PVIPRHR2.png'), 'a.png');
      expect(unhashedMediaFileName('LICENSE-3KIEXZKG'), 'LICENSE');
      expect(unhashedMediaFileName('my-icon.svg'), 'my-icon.svg');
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
@import url("https://x.y/theme.css");
@import "/theme.css";
@namespace svg url(http://www.w3.org/2000/svg);
.a { a: url(/root.png); b: url(//x/y.png); c: url(data:image/png;base64,AA); d: url(#frag); e: url(); f: url(blob:x) }
''';
      write('lib/app/a.css', css);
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
.b { background: url(packages/ui/logo.png); cursor: url(~icons/font/i.woff2) }
''');
      final r = compile(compiler(), 'lib/app/a.css');
      expect(r.css, '''
.a { background: url("./media/logo-PVIPRHR2.png"); src: url("./media/i-3KIEXZKG.woff2?#iefix") format("woff2"); }
.b { background: url(packages/ui/logo.png); cursor: url(~icons/font/i.woff2) }
''');
      expect(r.diagnostics.single.message, contains('You can remove the tilde'));
    });

    test('URLs of Sass partials of other directories', () {
      write('node_modules/icons/package.json', '{"name": "icons"}');
      write('node_modules/icons/font/i.woff2', 'woff2');
      write('lib/shared/star.svg', '<svg/>');
      write('lib/shared/_icons.scss', r'''
$base: '/static'; $name: 'star.svg';
@import url(https://x.y/other.css);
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

    group('@import', () {
      test('bundles stylesheets, whose URLs are relative to them', () {
        write('lib/app/a.css', '@import "../theme/theme.css";\n@import url(nope.css);\n.a { b: url(a.png) }\n');
        write('lib/theme/theme.css', '@import url("deep/d.scss") print;\n.t { c: url(t.svg), url(nope.png) }\n');
        write('lib/theme/t.svg', '<svg/>');
        write('lib/theme/deep/d.scss', r"""$x: 1px; @use 'p'; .d { w: $x; e: url('../../app/a.png') }""");
        write('lib/theme/deep/_p.scss', '.p { f: url(p.png) }');
        write('lib/theme/deep/p.png', 'png');
        final c = compiler();
        final r = compile(c, 'lib/app/a.css');
        expect(r.css, '''
@import "nope.css";

/* lib/theme/deep/d.scss */
@media print {
  .p {
    f: url("./media/p-PVIPRHR2.png");
  }
  .d {
    w: 1px;
    e: url("./media/a-PVIPRHR2.png");
  }
}

/* lib/theme/theme.css */
.t {
  c: url("./media/t-YOVI65JH.svg"), url("../theme/nope.png");
}

/* lib/app/a.css */
.a {
  b: url("./media/a-PVIPRHR2.png");
}
''');
        expect(r.diagnostics.map((d) => '$d'.split(': it is').first), unorderedEquals([
          '${path('lib/app/a.css')}:2:9: warning: Could not resolve "nope.css"',
          '${path('lib/theme/theme.css')}:2:21: warning: Could not resolve "nope.png"',
        ]));
        expect(media(r).values, unorderedEquals(['lib/theme/deep/p.png', 'lib/app/a.png', 'lib/theme/t.svg']));
        expect(r.inputs, containsAll([path('lib/theme/theme.css'), path('lib/theme/deep/_p.scss')]));

        // Recompiled when an imported file, or one it loads, changes.
        write('lib/theme/deep/_p.scss', '.p2 { g: h }');
        c.beginBuild();
        expect(compile(c, 'lib/app/a.css').css, contains('.p2 {'));
        write('lib/app/nope.css', '.found { g: h }');
        c.beginBuild();
        expect(compile(c, 'lib/app/a.css').css, allOf(contains('.found {'), isNot(contains('@import'))));
      });

      test('of packages, minified and mapped', () {
        write('node_modules/icons/package.json', '{"name": "icons", "style": "css/i.css"}');
        write('node_modules/icons/css/i.css', '/*! (c) Icons */\n.i { src: url(../i.woff2) }');
        write('node_modules/icons/i.woff2', 'woff2');
        write('packages/ui/lib/ui.css', '.u { color: #ff0000 }');
        write('lib/app/a.scss', r"""@import url('icons'); @import url("package:ui/ui.css"); $c: blue; .a { color: $c }""");
        final r = compile(compiler(options: StyleOptions(sassPath: '', minify: true, sourceMap: true)), 'lib/app/a.scss');
        expect(r.css, '.i{src:url("./media/i-3KIEXZKG.woff2")}.u{color:red}.a{color:#00f}\n'
            '/*! Bundled license information:\n\nicons/css/i.css:\n  (*! (c) Icons *)\n*/\n');
        final map = jsonDecode(r.sourceMap!) as Map;
        expect(map['sources'], ['node_modules/icons/css/i.css', 'packages/ui/lib/ui.css', 'lib/app/a.scss']);
        expect(map['ignoreList'] ?? map['x_google_ignoreList'], [0]);
        expect(r.diagnostics, isEmpty);
      });

      test('that a package replaces or does without in browsers', () {
        write('node_modules/x/package.json',
            '{"browser": {"./a.css": false, "./b.css": "./c.css", "./i.png": false, "./j.png": "./k.png"}}');
        for (final name in ['a', 'b', 'c']) {
          write('node_modules/x/$name.css', '.$name { d: e }');
        }
        write('node_modules/x/i.png', 'i');
        write('node_modules/x/k.png', 'k');
        write('node_modules/x/m.css',
            '@import "./a.css"; @import "./b.css"; .m { b: url(./i.png); c: url(./j.png) }');
        write('lib/app/a.css', '@import "x/m.css"; @import "x/a.css"; .e { d: e }');
        final r = compile(compiler(options: StyleOptions(sassPath: '', minify: true)), 'lib/app/a.css');
        expect(r.diagnostics, isEmpty);
        expect(r.css, matches(r'^\.c\{d:e\}\.m\{b:url\(\);c:url\("\./media/k-\w+\.png"\)\}\.e\{d:e\}\n$'));
        final plain = compile(compiler(), 'lib/app/a.css');
        expect(plain.css, isNot(contains('data:')));
        expect(plain.inputs, everyElement(isNotEmpty));
      });

      test('of the imports of package.json', () {
        write('node_modules/x/package.json', '{"imports": {"#t": "./theme.css", "#y/*": "y/css/*.css"}}');
        write('node_modules/x/theme.css', '.t { a: b }');
        write('node_modules/x/m.css', '@import "#t"; @import "#y/z"; @import "#none";');
        write('node_modules/y/css/z.css', '.z { a: b }');
        write('lib/app/a.css', '@import "x/m.css";');
        final r = compile(compiler(options: StyleOptions(sassPath: '', minify: true)), 'lib/app/a.css');
        expect(r.css, '@import"#none";.t{a:b}.z{a:b}\n');
        expect(r.diagnostics.single.message, startsWith('Could not resolve "#none"'));
      });

      test('of global and inline stylesheets', () {
        write('web/css/site.scss', '@import "../../lib/app/a.css";\n@import "other.css";');
        write('web/css/other.css', '.o { p: url(../assets/bg.png) }');
        write('lib/app/a.css', '.a { b: url(a.png), url(../../web/assets/bg.png) }');
        expect(compile(compiler(), 'web/css/site.scss', global: true).css, '''
/* lib/app/a.css */
.a {
  b: url("../media/a-PVIPRHR2.png"), url("../assets/bg.png");
}

/* web/css/other.css */
.o {
  p: url(../assets/bg.png);
}

/* web/css/site.scss */
''');
        final inline = compiler().compileInline('@import "./a.css"; .x { y: z }',
            containingFile: path('lib/app/app.dart'), language: StyleLanguage.css, id: 'x');
        expect(inline.css, allOf(startsWith('/* lib/app/a.css */\n'), endsWith('/* lib/app/app.dart?x */\n.x {\n  y: z;\n}\n')));
      });

      test('of data: URLs, as esbuild bundles them', () {
        write('lib/app/a.css', '''
@import "data:text/css,body{color:red}" screen;
@import "data:text/css;charset=utf-8,b%7Bcolor:blue%7D%0A/* a long stylesheet with many characters in its url */ c { d: e }";
@import "data:text/plain,x";
@import "data:text/css,@import 'data:text/css;base64,bntvOnB9';";
l { m: n }
''');
        final r = compile(compiler(), 'lib/app/a.css');
        expect(r.diagnostics, isEmpty);
        expect(r.css, '''
@import "data:text/plain,x";

/* <data:text/css,body{color:red}> */
@media screen {
  body {
    color: red;
  }
}

/* <data:text/css;charset=utf-8,b%7Bcolor:blue%7D%0A/* a long styles...> */
b {
  color: blue;
}
c {
  d: e;
}

/* <data:text/css;base64,bntvOnB9> */
n {
  o: p;
}

/* <data:text/css,@import 'data:text/css;base64,bntvOnB9';> */

/* lib/app/a.css */
l {
  m: n;
}
''');
        final mapped = compile(compiler(options: StyleOptions(sassPath: '', sourceMap: true)), 'lib/app/a.css');
        expect((jsonDecode(mapped.sourceMap!) as Map)['sources'], containsAll(<String>['dataurl:data:text/css;base64,bntvOnB9', 'lib/app/a.css']));

        write('lib/app/a.css', '@import "data:text/css,a%zz{}"; @import "data:text/css,b{c:url(a.png)}";');
        final bad = compile(compiler(), 'lib/app/a.css');
        expect(bad.css, allOf(contains('@import "data:text/css,a%zz{}";'), contains('url(a.png)')));
        expect([for (final d in bad.diagnostics) d.message], [
          'Could not load data URL: invalid URL escape "%zz"',
          contains('(in the imported stylesheet <data:text/css,b{c:url(a.png)}>)'),
        ]);
      });

      test('a cycle ends, and the errors of an imported stylesheet are reported', () {
        write('lib/app/a.css', '@import "b.css"; .a { c: d }');
        write('lib/app/b.css', '@import "a.css"; .b { c: d }');
        expect(compile(compiler(), 'lib/app/a.css').css,
            '/* lib/app/b.css */\n.b {\n  c: d;\n}\n\n/* lib/app/a.css */\n.a {\n  c: d;\n}\n');
        write('lib/app/a.css', '@import "bad.scss";');
        write('lib/app/bad.scss', r'.a { c: $nope }');
        final bad = compile(compiler(), 'lib/app/a.css');
        expect(bad.failed, isTrue);
        expect('${bad.diagnostics.single}', startsWith('${path('lib/app/bad.scss')}:1:9: error: Undefined variable'));
        write('lib/app/a.css', '@import "x.less";');
        write('lib/app/x.less', '.a {\n  c: @nope;\n}');
        expect('${compile(compiler(), 'lib/app/a.css').diagnostics.single}',
            startsWith('${path('lib/app/x.less')}:2:6: error: variable @nope is undefined'));
      });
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
