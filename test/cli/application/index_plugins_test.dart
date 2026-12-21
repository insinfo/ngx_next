// Ports of the specs of the Angular CLI (@angular/build 22.3.0,
// src/utils/index-file/): nonce_spec.ts, auto-csp_spec.ts,
// inline-critical-css_spec.ts and inline-fonts_spec.ts.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/application/auto_csp.dart';
import 'package:ngx_next/src/cli/application/html_rewriting_stream.dart';
import 'package:ngx_next/src/cli/application/inline_critical_css.dart';
import 'package:ngx_next/src/cli/application/inline_fonts.dart';
import 'package:ngx_next/src/cli/application/nonce.dart';
import 'package:ngx_next/src/common/http/sha256.dart' show sha256Bytes;
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('addNonce', () {
    test('should add the nonce expression to all inline style tags', () {
      final result = addNonce('''
      <html><head><style>.a {color: red;}</style><style>.b {color: blue;}</style></head>
      <body><app ngCspNonce="{% nonce %}"></app></body></html>''');
      expect(result, contains('<style nonce="{% nonce %}">.a {color: red;}</style>'));
      expect(result, contains('<style nonce="{% nonce %}">.b {color: blue;}</style>'));
    });

    test('should add a lowercase nonce expression to style tags', () {
      expect(addNonce('<html><head><style>.a {color: red;}</style></head><body><app ngcspnonce="{% nonce %}"></app></body></html>'),
          contains('<style nonce="{% nonce %}">.a {color: red;}</style>'));
    });

    test('should preserve any pre-existing nonces', () {
      final result = addNonce('<html><head><style>.a {color: red;}</style><style nonce="{% otherNonce %}">.b {color: blue;}</style>'
          '</head><body><app ngCspNonce="{% nonce %}"></app></body></html>');
      expect(result, contains('<style nonce="{% nonce %}">.a {color: red;}</style>'));
      expect(result, contains('<style nonce="{% otherNonce %}">.b {color: blue;}</style>'));
    });

    test('should use the first nonce that is defined on the page', () {
      expect(
          addNonce('<html><head><style>.a {color: red;}</style></head><body><app ngCspNonce="{% nonce %}"></app>'
              '<other-app ngCspNonce="{% otherNonce %}"></other-app></body></html>'),
          contains('<style nonce="{% nonce %}">.a {color: red;}</style>'));
    });

    test('should to all script tags', () {
      final result = addNonce('''<html><head></head><body><app ngCspNonce="{% nonce %}"></app>
          <script>console.log('foo');</script><script src="./main.js"></script><script>console.log('bar');</script></body></html>''');
      expect(result, contains('<script nonce="{% nonce %}">console.log(\'foo\');</script>'));
      expect(result, contains('<script src="./main.js" nonce="{% nonce %}"></script>'));
      expect(result, contains('<script nonce="{% nonce %}">console.log(\'bar\');</script>'));
    });

    test('should add the nonce expression to stylesheet and modulepreload link tags', () {
      final result = addNonce('<html><head><link rel="stylesheet" href="styles.css"><link rel="modulepreload" href="main.js">'
          '<link rel="preload" href="font.woff2" as="font"><link rel="Stylesheet" href="s2.css"><link rel="MODULEPRELOAD" href="m2.js">'
          '</head><body><app ngCspNonce="{% nonce %}"></app></body></html>');
      expect(result, contains('<link rel="stylesheet" href="styles.css" nonce="{% nonce %}">'));
      expect(result, contains('<link rel="modulepreload" href="main.js" nonce="{% nonce %}">'));
      expect(result, contains('<link rel="preload" href="font.woff2" as="font">'));
      expect(result, contains('<link rel="Stylesheet" href="s2.css" nonce="{% nonce %}">'));
      expect(result, contains('<link rel="MODULEPRELOAD" href="m2.js" nonce="{% nonce %}">'));
    });

    test('a page without ngCspNonce is not changed', () {
      const html = '<html><head><script defer src="a.js"></script></head></html>';
      expect(addNonce(html), html);
      expect(findNonce(html), isNull);
    });
  });

  group('autoCsp', () {
    List<String> csps(String html) => [
          for (final m in RegExp(r'<meta http-equiv="Content-Security-Policy" content="([^"]*)">').allMatches(html)) m[1]!,
        ];
    final single = RegExp(r"script-src 'strict-dynamic' 'sha256-[^']+' https: 'unsafe-inline';object-src 'none';base-uri 'self';");
    final two = RegExp(r"script-src 'strict-dynamic' (?:'sha256-[^']+' ){2}https: 'unsafe-inline';object-src 'none';base-uri 'self';");
    final four = RegExp(r"script-src 'strict-dynamic' (?:'sha256-[^']+' ){4}https: 'unsafe-inline';object-src 'none';base-uri 'self';");
    int scripts(String html) => RegExp('<script>', caseSensitive: false).allMatches(html).length;

    test('should rewrite a single inline script', () {
      final result = autoCsp('''
      <html><head></head><body><script>console.log('foo');</script><div>Some text </div></body></html>''');
      expect(csps(result), hasLength(1));
      expect(csps(result)[0], matches(single));
      expect(csps(result)[0], contains(hashTextContent("console.log('foo');")));
    });

    test('should rewrite a single source script, in place', () {
      final result = autoCsp('<html><head></head><body><div>Some text</div><script src="./main.js"></script></body></html>');
      expect(csps(result)[0], matches(single));
      expect(result, contains('''const scripts = [['./main.js', "", false, false, null, null]];'''));
      expect(result, matches(RegExp(r'Some text<\/div>\s*<script>\(\(\) => {\s*const scripts = ')));
    });

    test('should rewrite a multiple source scripts with attributes', () {
      final result = autoCsp('''
      <html>
        <head>
          <script src="./head.js"></script>
        </head>
        <body>
          <script src="./main1.js"></script>
          <script async src="./main2.js"></script>
          <script type="module" async defer src="./main3.js"></script>
          <script type="application/not-javascript" src="./main4.js"></script>
          <div>Some text </div>
        </body>
      </html>''');
      expect(csps(result), hasLength(1));
      expect(csps(result)[0], matches(two));
      expect(
          result,
          contains('''const scripts = [['./main1.js', "", false, false, null, null],['./main2.js', "", true, false, null, null],'''
              '''['./main3.js', "module", true, true, null, null]];'''));
      expect(result, contains('</script></head>'));
      expect(scripts(result), 2);
    });

    test('should rewrite source scripts with weird URLs', () {
      final result = autoCsp(r'''
      <html><head></head><body>
          <script src="/foo&amp;bar"></script>
          <script src="/one'two\'three\\'four\\\'five"></script>
          <script src="/one&two&amp;three&amp;amp;four"></script>
          <script src="./</script>"></script>
          <div>Some text </div>
      </body></html>''');
      expect(csps(result)[0], matches(single));
      expect(result, contains("'/foo&bar'"));
      expect(result, contains(r"'/one\'two%5C\'three%5C%5C\'four%5C%5C%5C\'five'"));
      expect(result, contains("'/one&two&three&amp;four'"));
      expect(result, contains("'./%3C/script%3E'"));
    });

    test('should rewrite all script tags', () {
      final result = autoCsp('''
      <html><head></head><body>
          <script>console.log('foo');</script>
          <script src="./main.js"></script>
          <script src="./main2.js"></script>
          <script>console.log('bar');</script>
          <script src="./main3.js"></script>
          <script src="./main4.js"></script>
          <div>Some text </div>
      </body></html>''');
      expect(csps(result)[0], matches(four));
      expect(csps(result)[0], contains(hashTextContent("console.log('foo');")));
      expect(csps(result)[0], contains(hashTextContent("console.log('bar');")));
      expect(
          result,
          matches(RegExp(r"""console.log\('foo'\);<\/script>\s*<script>\(\(\) => {\s*const scripts = \[\['.\/main.js', "", false, false, null, null\],\['.\/main2.js', "", false, false, null, null\]\];[\s\S]*console.log\('bar'\);""")));
      expect(scripts(result), 4);
    });

    test('should write a loader script that appends to head', () {
      final result = autoCsp('<html><head><script src="./head.js"></script></head><body><div>Some text </div></body></html>');
      expect(csps(result)[0], matches(single));
      expect(result, contains('document.lastElementChild.appendChild'));
      expect(result, contains('</script></head>'));
      expect(scripts(result), 1);
    });

    test('should rewrite a single inline script with CRLF', () {
      final result = autoCsp("<html><head></head><body><script>\r\nconsole.log('foo');\r\n</script><div>Some text </div></body></html>\r\n");
      expect(result, isNot(contains('\r\n')));
      expect(csps(result)[0], matches(single));
      expect(csps(result)[0], contains(hashTextContent("\r\nconsole.log('foo');\r\n")));
    });

    test('should preserve integrity and crossorigin attributes, and map an empty crossorigin to anonymous', () {
      expect(
          autoCsp('<html><head></head><body><script src="./main.js" type="module" crossorigin="anonymous" integrity="sha384-xyz123"></script></body></html>'),
          contains('''const scripts = [['./main.js', "module", false, false, "sha384-xyz123", "anonymous"]];'''));
      expect(autoCsp('<html><head></head><body><script src="./main.js" integrity="sha384-xyz123"></script></body></html>'),
          contains('''const scripts = [['./main.js', "", false, false, "sha384-xyz123", null]];'''));
      expect(autoCsp('<html><head></head><body><script src="./main.js" crossorigin></script></body></html>'),
          contains('''const scripts = [['./main.js', "", false, false, null, "anonymous"]];'''));
    });

    test('script types', () {
      expect(autoCsp('<html><head></head><body><script src="./main.js" type="Text/JavaScript ; charset=utf-8"></script></body></html>'),
          contains('''const scripts = [['./main.js', "Text/JavaScript ; charset=utf-8", false, false, null, null]];'''));
      expect(autoCsp('<html><head></head><body><script src="./main.js" type="Module"></script></body></html>'),
          contains('''const scripts = [['./main.js', "Module", false, false, null, null]];'''));
      final json = autoCsp('<html><head></head><body><script src="./data.json" type="application/json"></script></body></html>');
      expect(json, contains('<script src="./data.json" type="application/json"></script>'));
      expect(json, isNot(contains('const scripts =')));
      expect(
          autoCsp('''<html><head></head><body><script src="./main.js" type="text/javascript;']];var x=1;var junk=[['a','b"></script></body></html>'''),
          contains('''const scripts = [['./main.js', "text/javascript;']];var x=1;var junk=[['a','b", false, false, null, null]];'''));
      final closing = autoCsp('<html><head></head><body><script src="./main.js" type="text/javascript;</script><script>x</script>"></script></body></html>');
      expect(RegExp('<script', caseSensitive: false).allMatches(closing).length, 1);
    });

    test('wasm-unsafe-eval for dart2wasm (ngx)', () {
      expect(autoCsp('<html><head></head><body><script src="m.js"></script></body></html>', wasmUnsafeEval: true),
          contains("'unsafe-inline' 'wasm-unsafe-eval';"));
    });

    test('isJavascriptMimeType', () {
      for (final t in ['text/javascript', 'application/x-javascript', 'text/javascript1.5', 'text/javascript; charset=utf-8',
        '  text/javascript  ', ' application/javascript ; version=1.0 ', 'APPLICATION/JAVASCRIPT']) {
        expect(isJavascriptMimeType(t), isTrue, reason: t);
      }
      for (final t in ['application/json', 'text/css', 'importmap', 'module', '', 'text / javascript', 'text/java script']) {
        expect(isJavascriptMimeType(t), isFalse, reason: t);
      }
    });

    test('text keeps its meaning: references decoded and escaped again, raw text as it is', () {
      late final RewritingStream stream;
      stream = RewritingStream(onText: (text, raw) => stream.emitText(text));
      expect(stream.transform('<p>a &amp; b &copy; &lt;x&gt;</p><title>&amp;</title><style>a>b{}</style>'),
          '<p>a &amp; b \u00A9 &lt;x&gt;</p><title>&amp;</title><style>a>b{}</style>');
    });
  });

  group('inlineCriticalCss', () {
    const styles = {
      'styles.css': 'body { margin: 0; }\nhtml { color: white; }\n',
      'theme.css': 'span { color: blue; }\np { color: blue; }\n',
    };
    String page(String deployUrl, [String body = '']) => '''
      <html>
      <head>
        <link href="${deployUrl}styles.css" rel="stylesheet">
        <link href="${deployUrl}theme.css" rel="stylesheet">
      </head>
      <body>$body</body>
    </html>''';

    test('should inline critical css (compressed)', () {
      final r = inlineCriticalCss(page(''), styles);
      expect(r.errors, isEmpty);
      expect(r.warnings, isEmpty);
      expect(r.content, contains('<link href="styles.css" rel="stylesheet" media="print" data-beasties-media="all">'));
      expect(r.content, contains('<link href="theme.css" rel="stylesheet" media="print" data-beasties-media="all">'));
      expect(r.content, isNot(contains('color: blue')));
      expect(r.content, contains('<style>body{margin:0}html{color:white}</style>'));
    });

    test('should inline critical css when using deployUrl', () {
      final r = inlineCriticalCss(page('http://cdn.com/'), styles, deployUrl: 'http://cdn.com');
      expect(r.warnings, isEmpty);
      expect(r.content,
          contains('<link href="http://cdn.com/styles.css" rel="stylesheet" media="print" data-beasties-media="all">'));
      expect(r.content, contains('<style>body{margin:0}html{color:white}</style>'));
    });

    test('should process the inline onload handlers and style tag when ngCspNonce is specified', () {
      for (final attribute in ['ngCspNonce', 'ngcspnonce']) {
        final r = inlineCriticalCss(page('', '<app $attribute="{% nonce %}"></app>'), styles);
        expect(r.content, contains('<noscript><link href="theme.css" rel="stylesheet"></noscript>'));
        expect(r.content, contains('<script nonce="{% nonce %}">'));
        expect(r.content, contains('<style nonce="{% nonce %}">body{margin:0}html{color:white}</style>'));
      }
    });

    test('should not modify the document for external stylesheets', () {
      const html = '<!doctype html><html lang="en"><head><meta charset="utf-8">'
          '<link rel="stylesheet" href="https://google.com/styles.css"></head><body></body></html>';
      final r = inlineCriticalCss(html, styles);
      expect(r.content, contains('<link rel="stylesheet" href="https://google.com/styles.css"></head>'));
    });

    test('should clean up empty values from valueless attributes like defer and nomodule', () {
      final r = inlineCriticalCss(
          '<html><head><link rel="stylesheet" href="styles.css"><script src="main.js" defer="" nomodule=""></script></head><body></body></html>',
          styles);
      expect(r.content, contains('<script src="main.js" defer nomodule></script>'));
    });

    test('should capture warnings from beasties', () {
      final r = inlineCriticalCss('<html><head><link href="missing.css" rel="stylesheet"></head><body></body></html>', styles);
      expect(r.warnings, isNotEmpty);
      expect(r.warnings.first, contains('missing.css'));
    });

    test('should retain nonce on stylesheet links and noscript fallback', () {
      final r = inlineCriticalCss(
          '<html><head><link href="styles.css" rel="stylesheet" nonce="test-nonce"></head><body></body></html>', styles);
      expect(r.content,
          contains('<link href="styles.css" rel="stylesheet" nonce="test-nonce" media="print" data-beasties-media="all">'));
      expect(r.content, contains('<noscript><link href="styles.css" rel="stylesheet" nonce="test-nonce"></noscript>'));
    });
  });

  group('InlineFontsProcessor', () {
    late Directory temp;
    setUp(() => temp = Directory.systemTemp.createTempSync('ngx_inline_fonts'));
    tearDown(() => temp.deleteSync(recursive: true));

    const url = 'https://fonts.googleapis.com/css2?family=Roboto';
    const content = '@font-face { font-family: Roboto; src: url(roboto.woff2); }';
    String sha(String s) => sha256Bytes(utf8.encode(s)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    test('disk cache: saved, reused, corrupted entries fetched again', () async {
      var requests = 0;
      Future<String> fetch(Uri u) async {
        requests++;
        expect('$u', url);
        return content;
      }

      final cacheDirectory = p.join(temp.path, 'cache');
      expect(await InlineFontsProcessor(cacheDirectory: cacheDirectory, fetch: fetch).processUrl(url), content);
      final cacheFile = File(p.join(cacheDirectory, 'angular-build-fonts', sha(url)));
      expect(cacheFile.readAsStringSync(), '${sha(content)}$content');
      expect(await InlineFontsProcessor(cacheDirectory: cacheDirectory, fetch: fetch).processUrl(url), content);
      expect(requests, 1);
      cacheFile.writeAsStringSync('${'0' * 64}corrupted');
      expect(await InlineFontsProcessor(cacheDirectory: cacheDirectory, fetch: fetch).processUrl(url), content);
      expect(requests, 2);
    });

    test('inlines the stylesheets of the providers, with preconnect, and minifies with minify', () async {
      final processor = InlineFontsProcessor(
          minify: true,
          fetch: (u) async => '/* latin */\n@font-face {\n  font-family: \'Roboto\';\n  src: url(https://fonts.gstatic.com/r.woff2);\n}\n');
      final html = await processor.process('<html><head><link rel="stylesheet" href="https://fonts.googleapis.com/css?family=Roboto">'
          '<link rel="stylesheet" href="styles.css"></head><body></body></html>');
      expect(
          html,
          '<html><head><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>'
          "<style>@font-face{font-family:'Roboto';src:url(https://fonts.gstatic.com/r.woff2);}</style>"
          '<link rel="stylesheet" href="styles.css"></head><body></body></html>');
    });

    test('no preconnect when the page has it; other URLs are not fetched', () async {
      final processor = InlineFontsProcessor(fetch: (u) async => 'css');
      final html = await processor.process('<html><head><link rel="preconnect" href="https://fonts.gstatic.com/">'
          '<link rel="stylesheet" href="//fonts.googleapis.com/css?family=A"></head></html>');
      expect(html, '<html><head><link rel="preconnect" href="https://fonts.gstatic.com/"><style>css</style></head></html>');
      expect(processor.canInlineRequest('https://example.com/a.css'), isFalse);
      expect(processor.canInlineRequest('http://use.typekit.net/abc.css'), isTrue);
      expect(await processor.processUrl('https://example.com/a.css'), isNull);
    });

    test('a failed request is an error with the message of the CLI', () async {
      final processor = InlineFontsProcessor(fetch: (u) async => throw StateError('Inlining of fonts failed. $u returned status code: 404.'));
      expect(processor.process('<html><head><link rel="stylesheet" href="https://fonts.googleapis.com/x"></head></html>'),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('returned status code: 404'))));
    });
  });
}
