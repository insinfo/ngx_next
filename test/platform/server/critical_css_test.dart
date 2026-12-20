// CriticalCss and the port of Beasties behind it. The expectations of the
// Angular CLI are the ones of its `inline-critical-css_spec.ts`.
import 'package:ngx_next/server.dart';
import 'package:ngx_next/src/third_party/beasties/compiler.dart';
import 'package:ngx_next/src/third_party/beasties/runtime.dart';
import 'package:test/test.dart';

const String _script = "<script>$deferredMediaScript</script>";

String _page(String body, {String head = '<link rel="stylesheet" href="s.css">'}) =>
    '<!DOCTYPE html><html><head>$head</head><body>$body</body></html>';

/// The critical CSS of a page with [body].
String _critical(String css, String body, {String href = 's.css'}) {
  final html = CriticalCss({href: css}).inline(_page(body, head: '<link rel="stylesheet" href="$href">'));
  return RegExp('<style>(.*?)</style>', dotAll: true).firstMatch(html)?[1] ?? '';
}

String _text(String css, {String? href}) => compileCriticalStylesheet(css, href: href).rules.map((r) => r.text).join();

void main() {
  group('CriticalCss', () {
    const styles = {
      'styles.css': '\n      body { margin: 0; }\n      html { color: white; }\n    ',
      'theme.css': '\n      span { color: blue; }\n      p { color: blue; }\n    ',
    };
    String page(String deployUrl, [String body = '']) => '<html><head>'
        '<link href="${deployUrl}styles.css" rel="stylesheet"><link href="${deployUrl}theme.css" rel="stylesheet">'
        '</head><body>$body</body></html>';

    test('should inline critical css', () {
      expect(
          CriticalCss(styles).inline(page('')),
          '<html><head><style>body{margin:0}html{color:white}</style>'
          '<link href="styles.css" rel="stylesheet" media="print" data-beasties-media="all">'
          '<noscript><link href="styles.css" rel="stylesheet"></noscript>'
          '<link href="theme.css" rel="stylesheet" media="print" data-beasties-media="all">'
          '<noscript><link href="theme.css" rel="stylesheet"></noscript>'
          '</head><body>$_script</body></html>');
    });

    test('should inline critical css when using deployUrl', () {
      final html = CriticalCss(styles).inline(page('http://cdn.com/', '<p>a</p>'));
      expect(html, contains('<style>body{margin:0}html{color:white}p{color:blue}</style>'));
      expect(html,
          contains('<link href="http://cdn.com/theme.css" rel="stylesheet" media="print" data-beasties-media="all">'));
    });

    test('should use the CSP nonce of the page, or the given one', () {
      final critical = CriticalCss(styles);
      final html = critical.inline(page('', '<app ngCspNonce="{% nonce %}"></app>'));
      expect(html, contains('<style nonce="{% nonce %}">'));
      expect(html, contains('<script nonce="{% nonce %}">'));
      // Nonces shouldn't be added inside the `noscript` tags.
      expect(html, contains('<noscript><link href="theme.css" rel="stylesheet"></noscript>'));
      expect(critical.inline(page(''), nonce: 'a"b'), contains('<style nonce="a&quot;b">'));
    });

    test('should not modify the document for external stylesheets', () {
      final warnings = <String>[];
      final html = _page('<p>a</p>', head: '<link rel="stylesheet" href="https://google.com/styles.css?x" />');
      expect(CriticalCss({'other.css': 'p{a:b}'}, onWarning: warnings.add).inline(html), html);
      expect(warnings, ['Unable to locate stylesheet: https://google.com/styles.css?x']);
    });

    test('should keep the media and the rest of the page as written', () {
      const body = "<P Class='a  b' hidden>&nbsp;\u{130}<br/>x</P><!-- <p> -->";
      final html = CriticalCss({'s.css': '.b{c:d}'})
          .inline(_page(body, head: '<link id="q" rel=stylesheet href="/app/s.css?v=2" media="(width > 1px)" />'));
      // `>` is not a character to write in a script.
      expect(html,
          contains('<link id="q" rel=stylesheet href="/app/s.css?v=2" media="print" data-beasties-media="all" />'));
      expect(
          html, contains('<noscript><link rel=stylesheet href="/app/s.css?v=2" media="(width > 1px)" /></noscript>'));
      expect(html, contains('<style>.b{c:d}</style>'));
      expect(html, contains('<body>$body$_script</body>'));
    });

    test('should leave skipped links and the ones that are not elements', () {
      const links =
          '<!-- <link rel="stylesheet" href="s.css"> --><noscript><link rel="stylesheet" href="s.css"></noscript>'
          '<script>"<link rel=stylesheet href=s.css>"</script><link rel="stylesheet" href="s.css" data-beasties-skip>'
          '<link rel="alternate stylesheet" href="s.css">';
      final html = _page('<p>a</p>', head: links);
      expect(CriticalCss({'s.css': 'p{a:b}'}).inline(html), html);
      expect(
          CriticalCss({'s.css': 'p{a:b}'})
              .inline(_page('<p>a</p>', head: '$links<link rel="stylesheet" href="s.css">')),
          contains('$links<style>p{a:b}</style>'));
    });

    test('should share the result of pages with the same elements', () {
      final critical = CriticalCss({'s.css': '.a{a:b}.b{a:b}'});
      expect(critical.inline(_page('<i class="a">1</i>')), contains('<style>.a{a:b}</style>'));
      expect(critical.inline(_page('<i class="b">1</i>')), contains('<style>.b{a:b}</style>'));
      expect(critical.inline(_page('<i class="a">2</i>')), contains('<style>.a{a:b}</style>'));
    });

    test('should report what was not understood', () {
      final warnings = <String>[];
      CriticalCss({'s.css': 'a[]{b:c}/* critter:include */'}, onWarning: warnings.add);
      expect(warnings, hasLength(2));
      expect(warnings[1], contains('Did you mean "beasties:include"?'));
    });
  });

  group('matching', () {
    test('should match selectors exactly', () {
      const css = '.a .b{x:1}.a>.b{x:2}.a+.b{x:3}.a~.b{x:4}.a.b{x:5}[t=a]{x:6}[t~="B" i]{x:7}*>.b{x:8}';
      expect(_critical(css, '<i class="a"><i><i class="b"></i></i></i>'), '.a .b{x:1}*>.b{x:8}');
      expect(_critical(css, '<i class="a"><i class="b"></i></i>'), '.a .b{x:1}.a>.b{x:2}*>.b{x:8}');
      expect(_critical(css, '<i class="a"></i><i class="b"></i>'), '.a+.b{x:3}.a~.b{x:4}*>.b{x:8}');
      expect(_critical(css, '<br class="a"><i></i><i class="b"></i>'), '.a~.b{x:4}*>.b{x:8}');
      expect(_critical(css, '<i class="b a"></i>'), '.a.b{x:5}*>.b{x:8}');
      expect(_critical(css, '<i t="a b"></i><i t="a"></i>'), '[t=a]{x:6}[t~="B" i]{x:7}');
    });

    test('should keep only the selectors that match', () {
      expect(_critical('.a,.c, p:hover::before , .d .a{x:y}', '<p class="a"></p>'), '.a,p:hover::before{x:y}');
    });

    test('should decode the references of attributes', () {
      expect(_critical(r'.a\&b{x:y}[t="<é"]{x:z}', '<i class="a&amp;b" t="&lt;&eacute;"></i>'),
          r'.a\&b{x:y}[t="<é"]{x:z}');
    });

    test('should keep the at-rules around what is critical', () {
      expect(
          _critical(
              '@import "x.css";@layer a{.a{x:y}.b{x:y}}@media print{.b{x:y}}@media screen { .a{x:y} @supports (a:b){.a{x:z}} .c{d:e}}',
              '<i class="a"></i>'),
          '@import "x.css";@layer a{.a{x:y}}@media screen {.a{x:y}@supports (a:b){.a{x:z}}}');
    });

    test('should follow the directives in comments', () {
      expect(
          _critical(
              '/* beasties:include */.x{a:b}.y{a:b}/* beasties:exclude */.a{c:d}.a{a:b}'
                  '/* beasties:include start */.z{a:b}@media print{.w{a:b}}/* beasties:include end */.v{a:b}',
              '<i class="a"></i>'),
          '.x{a:b}.a{a:b}.z{a:b}@media print{.w{a:b}}');
    });

    test('should take the keyframes and the fonts that critical rules use', () {
      const css = ':root{--anim: spin}@keyframes spin{to{a:b}}@keyframes other{to{a:b}}'
          '@font-face{font-family:"My Font";src:url("f/a.woff2")}@font-face{font-family:Other;src:url(o.woff2)}'
          '@font-face{font-family:"My Font";src:url(greek.woff2);unicode-range:U+370-3FF}'
          ".a{animation:var(--anim) 1s;font:12px/1.5 'my  font', serif}";
      final html = CriticalCss({'css/s.css': css})
          .inline(_page('<i class="a">x</i>', head: '<link rel="stylesheet" href="css/s.css">'));
      expect(
          html,
          contains('<link rel="preload" as="font" crossorigin="anonymous" href="css/f/a.woff2">'
              '<style>:root{--anim:spin}@keyframes spin{to{a:b}}@font-face{font-family:"My Font";src:url("css/f/a.woff2")}'
              ".a{animation:var(--anim) 1s;font:12px/1.5 'my  font', serif}</style>"));
      expect(
          CriticalCss({'css/s.css': css})
              .inline(_page('<i class="a">\u{3B1}</i>', head: '<link rel="stylesheet" href="css/s.css">')),
          contains('css/greek.woff2'));
    });
  });

  group('compileCriticalStylesheet', () {
    test('should drop only the last semicolon of a block', () {
      expect(_text('a{color:red;}'), 'a{color:red}');
      expect(_text('a { color : red; b: c ; }'), 'a{color :red;b:c }');
      expect(_text('@page { margin: 1in; }'), '@page {margin:1in}');
    });

    test('should take a custom property up to its semicolon', () {
      expect(_text('a{--x: {a: b};--y:;c:d}'), 'a{--x:{a: b};--y:;c:d}');
    });

    test('should make sense of invalid CSS', () {
      expect(_text('} a{b:c'), 'a{b:c}');
      expect(_text('a{b:c d:e}'), 'a{b:c;d:e}');
      expect(_text('a{b:"c}'), contains('a{b:"c}'));
    });

    test('should make the URLs relative to the document', () {
      String url(String value, String href) => _text('a{b:url($value)}', href: href).split('url(')[1];
      expect(url('x.png', 'css/s.css'), 'css/x.png)}');
      expect(url(' "../x y.png" ', 'css/a/s.css'), '"css/x y.png")}');
      expect(url('x.png', 's.css'), 'x.png)}');
      expect(url('/x.png', 'css/s.css'), '/x.png)}');
      expect(url('data:,a', 'css/s.css'), 'data:,a)}');
      expect(url('../x.png', 'https://a.b/c/d/s.css?v=1'), 'https://a.b/c/x.png)}');
      expect(url('x.png', '//a.b/c/s.css'), '//a.b/c/x.png)}');
    });
  });

  test('should escape what would end the <style>', () {
    final html = CriticalCss({'s.css': 'i{content:"</style><script>"}[t="</STYLE>"]{a:b}'})
        .inline(_page('<i t="</STYLE>"></i>'));
    expect(html, contains(r'<style>i{content:"\3c /style><script>"}[t="\3c /STYLE>"]{a:b}</style>'));
  });

  test('CriticalCssProcessor should inline small stylesheets as a whole', () {
    final sheet = compileCriticalStylesheet('.a{b:c}.d{e:f}', href: 's.css');
    final page = _page('<i class="a"></i>');
    const whole = '<head><style>.a{b:c}.d{e:f}</style></head>';
    expect(CriticalCssProcessor([sheet], inlineThreshold: 100).process(page), contains(whole));
    expect(CriticalCssProcessor([sheet], minimumExternalSize: 100).process(page), contains(whole));
    expect(
        CriticalCssProcessor([sheet], minimumExternalSize: 5).process(page), contains('<style>.a{b:c}</style><link'));
    expect(CriticalCssProcessor([sheet], preload: StylesheetPreload.body).process(page),
        contains('<body><i class="a"></i><link rel="stylesheet" href="s.css"></body>'));
    expect(CriticalCssProcessor([sheet], preload: StylesheetPreload.none).process(page),
        contains('<style>.a{b:c}</style><link rel="stylesheet" href="s.css"></head>'));
  });
}
