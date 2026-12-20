@TestOn('vm')
library;

import 'package:ngx_next/src/compiler/styles/browser_targets.dart';
import 'package:test/test.dart';

void main() {
  test('parseBrowserTargets', () {
    String parse(List<String> queries) => '${parseBrowserTargets(queries)}';
    expect(parse(['chrome >= 111', 'Safari 16.4']), 'chrome111, safari16.4');
    // The lowest version counts.
    expect(parse(['ios_saf 15.2-15.3, ios_saf 16.0', 'ff 120', 'Firefox >=115']), 'firefox115, ios15.2');
    // Browsers that esbuild does not know are ignored.
    expect(parse(['and_chr 120', 'samsung 4', 'edge 119']), 'edge119');
    expect(parse(['safari TP']), 'safari999');
    expect(parse([]), '');
    for (final bad in ['last 2 versions', 'defaults', '> 0.5%', 'netscape 4', 'chrome', 'chrome < 100', 'not dead']) {
      expect(() => parse([bad]), throwsFormatException, reason: bad);
    }
    expect('$angularBrowserTargets', 'chrome119, edge119, firefox119, ios17, safari17');
  });

  test('LoweringFilter finds what may need a change', () {
    final filter = LoweringFilter(angularBrowserTargets);
    for (final css in [
      'a { b { color: red } }',
      'a { @media print { &:hover { color: red } } }',
      '& a { color: red }',
      '> a { color: red }',
      'a, + b { color: red }',
      'a { USER-SELECT : none }',
      'a { user-select/* x */: none }',
      r'a { user\2dselect: none }',
      'a { background: url(it\'s/*.png) } b { c { color: red } }',
      'a { background: linear-gradient(in oklab, red, blue) }',
    ]) {
      expect(filter.matches(css), isTrue, reason: css);
    }
    for (final css in [
      'a { color: red } b > c, d + e { color: blue }',
      '@media (min-width: 1px) { a { color: red } } @keyframes x { from { top: 0 } 50% { top: 1px } }',
      'a::before { content: "& { b { user-select" } /* b { c { } } */ c { color: red }',
      r'.sm\:flex { display: flex } i { content: "\f101" }',
      'a { -webkit-user-select: none; width: 100%; align-items: stretch; position: absolute; inset: 0 }',
      'a { color: oklch(0.5 0.1 20) }',
    ]) {
      expect(filter.matches(css), isFalse, reason: css);
    }
    final none = LoweringFilter(parseBrowserTargets([]));
    expect(none.matches('a { b { user-select: none } }'), isFalse);
    final old = LoweringFilter(parseBrowserTargets(['safari 12']));
    for (final css in [
      'a { inset: 0 }',
      'a { position: sticky }',
      'a { color: hwb(1 2% 3%) }',
      '@media (width >= 1px) { a { color: red } }',
      '@import "a.css" (width > 1px);',
    ]) {
      expect(old.matches(css), isTrue, reason: css);
    }
  });
}
