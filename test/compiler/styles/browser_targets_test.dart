@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/compiler/styles/browser_targets.dart';
import 'package:test/test.dart';

void main() {
  group('loadBrowserTargets', () {
    late Directory root;
    late List<String> warnings;
    setUp(() {
      root = Directory.systemTemp.createTempSync('browser_targets');
      warnings = [];
    });
    tearDown(() => root.deleteSync(recursive: true));

    String load({List<String>? queries, Map<String, String> environment = const {}}) =>
        '${loadBrowserTargets(root.path, queries: queries, environment: {
              'BROWSERSLIST_ROOT_PATH': root.path,
              ...environment,
            }, onWarning: warnings.add)}';

    test('the lowest version of each browser counts', () {
      expect(load(queries: ['chrome 120', 'Safari 17.4']), 'chrome120, safari17.4');
      expect(load(queries: ['ios_saf 17.6-17.7, ios_saf 18', 'ff 125', 'Firefox >=120']), 'firefox120, ios17.6');
      expect(load(queries: []), '');
      expect(warnings, isEmpty);
      expect(load(queries: ['safari TP']), 'safari999');
      // Browsers that esbuild does not know do not count.
      expect(load(queries: ['samsung 24', 'edge 119']), 'edge119');
      expect(() => load(queries: ['netscape 4']), throwsFormatException);
    });

    test('the default ones are those of Angular', () {
      const angular = 'chrome119, edge119, firefox119, ios17, safari17';
      expect('$angularBrowserTargets', angular);
      expect(load(), angular);
      expect(load(queries: [angularBrowserslist]), angular);
      expect(load(queries: ['defaults, chrome 121']), angular);
      expect(warnings, isEmpty);
    });

    test('the configuration of the project', () {
      File('${root.path}/.browserslistrc').writeAsStringSync('chrome 120\n[staging]\nsafari 17.4\n');
      expect(load(), 'chrome120');
      expect(load(environment: {'BROWSERSLIST_ENV': 'staging'}), 'safari17.4');
      expect(load(environment: {'BROWSERSLIST': 'edge 125'}), 'edge125');
      expect(load(queries: ['safari 18.0']), 'safari18');
    });

    test('warns about the browsers that Angular does not support', () {
      expect(load(queries: ['ie 11, chrome 60, chrome 100-101, chrome 120']), 'chrome100');
      expect(warnings, [
        contains('are ignored, as they have no ES modules: chrome 60, ie 11.'),
        contains('are not among those Angular 22 supports: chrome 101, chrome 100.'),
      ]);
    });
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
    final none = LoweringFilter(CssTargets(const {}));
    expect(none.matches('a { b { user-select: none } }'), isFalse);
    final old = LoweringFilter(browserTargets(['safari 12']));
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
