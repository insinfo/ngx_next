// Port of angular-cli/packages/angular/build/src/utils/index-file/augment-index-html_spec.ts
// (@angular/build 22.3.0), with the cases of the elements of index.html that
// reference files of the build (the Dart addition).
@TestOn('vm')
library;

import 'dart:convert';

import 'package:ngx_next/src/cli/application/augment_index_html.dart';
import 'package:ngx_next/src/cli/application/options.dart';
import 'package:test/test.dart';

String _oneLine(String html) => html.replaceAll(RegExp(r'(>\s+)'), '>').replaceAll(RegExp(r'\s+<'), '<');

final _languageDirection = languageDirectionFromLocales('lib/locales');

IndexHtmlTransformResult _augment({
  String html = '<html><head></head><body></body></html>',
  String? baseHref = '/',
  bool sri = false,
  List<IndexFile> files = const [],
  List<(String, bool)> entrypoints = const [('scripts', false), ('polyfills', true), ('main', true), ('styles', false)],
  String? lang,
  String? deployUrl,
  CrossOrigin crossOrigin = CrossOrigin.none,
  List<IndexHint> hints = const [],
  List<String>? imageDomains,
  Map<String, String>? chunksIntegrity,
  Map<String, String> references = const {},
  Map<String, String>? deferredChunksIntegrity,
  String Function(String)? loadOutputFile,
}) =>
    augmentIndexHtml(AugmentIndexHtmlOptions(
      html: html,
      baseHref: baseHref,
      sri: sri,
      files: files,
      loadOutputFile: loadOutputFile ?? (_) => '',
      entrypoints: entrypoints,
      lang: lang,
      languageDirection: _languageDirection,
      deployUrl: deployUrl,
      crossOrigin: crossOrigin,
      hints: hints,
      imageDomains: imageDomains,
      chunksIntegrity: chunksIntegrity,
      references: references,
      deferredChunksIntegrity: deferredChunksIntegrity,
    ));

void main() {
  const files = [
    IndexFile('styles.css', extension: '.css', name: 'styles'),
    IndexFile('runtime.js', extension: '.js', name: 'main'),
    IndexFile('main.js', extension: '.js', name: 'main'),
    IndexFile('runtime.js', extension: '.js', name: 'polyfills'),
    IndexFile('polyfills.js', extension: '.js', name: 'polyfills'),
  ];

  test('can generate index.html', () {
    expect(_augment(files: files).content, _oneLine('''
      <html>
        <head><base href="/">
          <link rel="stylesheet" href="styles.css">
        </head>
        <body>
          <script src="runtime.js" type="module"></script>
          <script src="polyfills.js" type="module"></script>
          <script src="main.js" type="module"></script>
        </body>
      </html>
    '''));
  });

  test('should replace base href value', () {
    expect(_augment(html: '<html><head><base href="/"></head><body></body></html>', baseHref: '/Apps/').content,
        _oneLine('<html><head><base href="/Apps/"></head><body></body></html>'));
  });

  test('should add lang and dir LTR attribute for French (fr)', () {
    expect(_augment(lang: 'fr').content,
        _oneLine('<html lang="fr" dir="ltr"><head><base href="/"></head><body></body></html>'));
  });

  test('should add lang and dir RTL attribute for Pashto (ps)', () {
    expect(_augment(lang: 'ps').content,
        _oneLine('<html lang="ps" dir="rtl"><head><base href="/"></head><body></body></html>'));
  });

  test('should fallback to use language ID to set the dir attribute (en-US)', () {
    final r = _augment(lang: 'en-US');
    expect(r.warnings, isEmpty);
    expect(r.content, '<html lang="en-US" dir="ltr"><head><base href="/"></head><body></body></html>');
  });

  test('should work when lang (locale) is not provided by the locale data', () {
    final r = _augment(lang: 'xx-XX');
    expect(r.warnings, ["Locale data for 'xx-XX' cannot be found. 'dir' attribute will not be set for this locale."]);
    expect(r.content, '<html lang="xx-XX"><head><base href="/"></head><body></body></html>');
  });

  test("should add script and link tags even when body and head element doesn't exist", () {
    expect(
        _augment(html: '<app-root></app-root>', files: files).content,
        _oneLine('''
      <link rel="stylesheet" href="styles.css">
      <script src="runtime.js" type="module"></script>
      <script src="polyfills.js" type="module"></script>
      <script src="main.js" type="module"></script>
      <app-root></app-root>
    '''));
  });

  const preconnects = [IndexHint('http://example.com', 'preconnect'), IndexHint('http://example.com', 'dns-prefetch')];
  for (final (crossOrigin, attribute) in [
    (CrossOrigin.useCredentials, ' crossorigin="use-credentials"'),
    (CrossOrigin.anonymous, ' crossorigin'),
    (CrossOrigin.none, ''),
  ]) {
    test('should add preconnect and dns-prefetch hints when provided with "${crossOrigin.value}" cross origin', () {
      final r = _augment(crossOrigin: crossOrigin, hints: preconnects);
      expect(r.warnings, isEmpty);
      expect(
          r.content,
          '<html><head><base href="/"><link rel="preconnect" href="http://example.com"$attribute>'
          '<link rel="dns-prefetch" href="http://example.com"$attribute></head><body></body></html>');
    });
  }

  test('should add modulepreload hint when provided, without crossorigin', () {
    for (final crossOrigin in [CrossOrigin.none, CrossOrigin.anonymous]) {
      final r = _augment(
          crossOrigin: crossOrigin,
          hints: const [IndexHint('x.js', 'modulepreload'), IndexHint('y/z.js', 'modulepreload')]);
      expect(r.content,
          '<html><head><base href="/"></head><body><link rel="modulepreload" href="x.js"><link rel="modulepreload" href="y/z.js"></body></html>');
    }
  });

  test('should add prefetch/preload hints with as=script or as=style', () {
    expect(
        _augment(hints: const [IndexHint('x.js', 'prefetch'), IndexHint('y/z.js', 'preload')]).content,
        '<html><head><base href="/"><link rel="prefetch" href="x.js" as="script">'
        '<link rel="preload" href="y/z.js" as="script"></head><body></body></html>');
    expect(
        _augment(hints: const [IndexHint('x.css', 'prefetch'), IndexHint('y/z.css', 'preload')]).content,
        '<html><head><base href="/"><link rel="prefetch" href="x.css" as="style">'
        '<link rel="preload" href="y/z.css" as="style"></head><body></body></html>');
    expect(
        _augment(hints: const [
          IndexHint('https://example.com/x?a=1', 'prefetch', as: 'style'),
          IndexHint('http://example.com/y?b=2', 'preload', as: 'style'),
        ]).content,
        '<html><head><base href="/"><link rel="prefetch" href="https://example.com/x?a=1" as="style">'
        '<link rel="preload" href="http://example.com/y?b=2" as="style"></head><body></body></html>');
  });

  test('should not add deploy URL to hints with an absolute or root-relative URL', () {
    expect(
        _augment(deployUrl: 'https://localhost/', hints: const [IndexHint('http://example.com/y?b=2', 'preload')])
            .content,
        '<html><head><base href="/"><link rel="preload" href="http://example.com/y?b=2"></head><body></body></html>');
    expect(_augment(deployUrl: 'https://example.com/', hints: const [IndexHint('/y?b=2', 'preload')]).content,
        '<html><head><base href="/"><link rel="preload" href="/y?b=2"></head><body></body></html>');
  });

  test('should add `.mjs` script tags', () {
    expect(
        _augment(files: const [IndexFile('main.mjs', extension: '.mjs', name: 'main')], entrypoints: const [('main', true)])
            .content,
        contains('<script src="main.mjs" type="module"></script>'));
  });

  test('should reject non-module `.mjs` scripts', () {
    expect(
        () => _augment(
            files: const [IndexFile('main.mjs', extension: '.mjs', name: 'main')], entrypoints: const [('main', false)]),
        throwsA(isA<StateError>().having((e) => e.message, 'message', '`.mjs` files *must* set `isModule` to `true`.')));
  });

  test('should escape `<` characters in inline importmap JSON', () {
    final content = _augment(sri: true, chunksIntegrity: {'lazy<chunk.js': 'sha384-abc'}).content;
    final match = RegExp(r'<script type="importmap">([^<]+)<\/script>').firstMatch(content);
    expect(match, isNotNull);
    expect(match![1], contains(r'./lazy\u003cchunk.js'));
    expect(match[1], isNot(contains('./lazy<chunk.js')));
    expect(jsonDecode(match[1]!), {
      'integrity': {'./lazy<chunk.js': 'sha384-abc'}
    });
  });

  test('should add image domain preload tags, without duplicates', () {
    expect(
        _augment(imageDomains: ['https://www.example.com', 'https://www.example2.com']).content,
        '<html><head><base href="/"><link rel="preconnect" href="https://www.example.com" data-ngimg>'
        '<link rel="preconnect" href="https://www.example2.com" data-ngimg></head><body></body></html>');
    expect(_augment(imageDomains: []).content, '<html><head><base href="/"></head><body></body></html>');
    expect(
        _augment(
                html: '<html><head><link rel="preconnect" href="https://www.example1.com"></head><body></body></html>',
                imageDomains: ['https://www.example1.com', 'https://www.example2.com'])
            .content,
        '<html><head><base href="/"><link rel="preconnect" href="https://www.example1.com">'
        '<link rel="preconnect" href="https://www.example2.com" data-ngimg></head><body></body></html>');
  });

  group('self-closing tags', () {
    test('should return an error when used on a not supported element', () {
      final r = _augment(html: '''
          <html>
            <body>
              <app-root />
            </body>
          </html>'
        ''');
      expect(r.errors, ["Invalid self-closing element in index HTML file: '<app-root />'."]);
    });

    test('should not return an error when used on a supported element', () {
      final r = _augment(html: '''
          <html>
            <body>
              <br />
              <app-root><app-root>
            </body>
          </html>'
        ''');
      expect(r.errors, isEmpty);
    });
  });

  group('elements that reference files of the build', () {
    const page = '<!DOCTYPE html>\n<html lang="en">\n<head>\n  <link rel="stylesheet" href="styles.css">\n'
        '  <script defer src="main.dart.js"></script>\n</head>\n<body>\n  <app-root></app-root>\n</body>\n</html>\n';
    const built = [
      IndexFile('styles-ABCDEFGH.css', extension: '.css', name: 'styles'),
      IndexFile('main-IJKLMNOP.js', extension: '.js', name: 'main'),
    ];
    const references = {'styles.css': 'styles-ABCDEFGH.css', 'main.dart.js': 'main-IJKLMNOP.js'};

    test('are updated in place instead of inserting new ones', () {
      final r = _augment(
          html: page,
          baseHref: null,
          files: built,
          entrypoints: const [('styles', false), ('main', false)],
          references: references);
      expect(
          r.content,
          '<!DOCTYPE html>\n<html lang="en">\n<head>\n  <link rel="stylesheet" href="styles-ABCDEFGH.css">\n'
          '  <script defer="" src="main-IJKLMNOP.js"></script>\n</head>\n<body>\n  <app-root></app-root>\n</body>\n</html>\n');
    });

    test('get the deploy URL, crossorigin and integrity', () {
      final r = _augment(
          html: page,
          baseHref: '/app/',
          sri: true,
          deployUrl: 'https://cdn.example.com/',
          files: built,
          entrypoints: const [('styles', false), ('main', false)],
          references: references,
          loadOutputFile: (file) => 'contents of $file');
      expect(r.content, contains('<head><base href="/app/">'));
      expect(
          r.content,
          contains('<link rel="stylesheet" href="https://cdn.example.com/styles-ABCDEFGH.css" crossorigin="anonymous" '
              'integrity="${sriIntegrity('contents of styles-ABCDEFGH.css')}">'));
      expect(
          r.content,
          contains('<script defer="" src="https://cdn.example.com/main-IJKLMNOP.js" crossorigin="anonymous" '
              'integrity="${sriIntegrity('contents of main-IJKLMNOP.js')}"></script>'));
      expect(r.content, isNot(contains('<script src=')));
    });

    test('are matched with ./ and query strings, not when absolute', () {
      final r = _augment(
          html: '<html><head><link rel="stylesheet" href="./styles.css?v=1"><link rel="stylesheet" href="/styles.css">'
              '</head><body></body></html>',
          baseHref: null,
          files: built,
          entrypoints: const [('styles', false), ('main', false)],
          references: references);
      expect(r.content, contains('<link rel="stylesheet" href="styles-ABCDEFGH.css">'));
      expect(r.content, contains('<link rel="stylesheet" href="/styles.css">'));
      // The script is not referenced: inserted.
      expect(r.content, endsWith('<script src="main-IJKLMNOP.js" defer></script></body></html>'));
    });
  });

  group('the loader of the deferred parts of dart2js', () {
    test('is first in <head>, after <base>, with sri', () {
      final r = _augment(sri: true, deferredChunksIntegrity: {'chunk-AAAAAAAA.js': 'sha384-x'});
      expect(r.content, startsWith('<html><head><base href="/"><script>(function(){var i={"chunk-AAAAAAAA.js":"sha384-x"};'));
      expect(r.content, contains('self.dartDeferredLibraryLoader=function(u,s,e){'));
      expect(r.content, contains('t.crossOrigin="anonymous";'));
    });

    test('is written without a base href too, and not without sri', () {
      expect(_augment(baseHref: null, sri: true, deferredChunksIntegrity: {'chunk-A.js': 'sha384-x'}).content,
          startsWith('<html><head><script>'));
      expect(_augment(deferredChunksIntegrity: {'chunk-A.js': 'sha384-x'}).content, isNot(contains('<script>')));
    });
  });

  test('generateUrl', () {
    expect(generateUrl('main.js', null), 'main.js');
    expect(generateUrl('main.js', 'https://cdn/'), 'https://cdn/main.js');
    for (final url in ['/main.js', '//cdn/main.js', 'http://x/main.js', 'data:text/js,1']) {
      expect(generateUrl(url, 'https://cdn/'), url);
    }
  });
}
