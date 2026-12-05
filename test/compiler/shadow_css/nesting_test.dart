// Ported from angular/packages/compiler/test/shadow_css/nesting_spec.ts
//
// Note: TS template literals that start with a newline are written as
// `'\n' '''...` because Dart drops the first line of a multi-line string
// literal when it is empty.

import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('ShadowCss nesting', () {
    test('should shim simple nested selector', () {
      const css = '\n'
          '''
      .parent {
        color: blue;
        background: red;

        .child {
          color: red;
          background: blue;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;
        background: red;

        .child[contenta] {
          color: red;
          background: blue;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim nested selector with ampersand', () {
      const css = '\n'
          '''
      .parent {
        color: blue;
        background: red;

        & .child {
          color: red;
          background: blue;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;
        background: red;

        & .child[contenta] {
          color: red;
          background: blue;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim selector with modifier applying to ampersand', () {
      const css = '\n'
          '''
      .parent {
        color: blue;

        &.modifier {
          color: red;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;

        &.modifier[contenta] {
          color: red;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim selector with multiple ampersands', () {
      const css = '\n'
          '''
      .parent {
        color: blue;

        & ~ & {
          color: red;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;

        & ~ & {
          color: red;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim nested selector with multiple child selectors', () {
      const css = '\n'
          '''
      .parent {
        color: blue;
        background: red;

        .child {
          color: red;
          background: blue;
        }

        .other-child {
          color: green;
          background: yellow;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;
        background: red;

        .child[contenta] {
          color: red;
          background: blue;
        }

        .other-child[contenta] {
          color: green;
          background: yellow;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim nested selector followed by declarations', () {
      const css = '\n'
          '''
      .parent {
        color: blue;

        .child {
          color: red;
          background: blue;
        }

        background: red;

        .other-child {
          color: green;
          background: yellow;
        }

        font-family: sans-serif;
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;

        .child[contenta] {
          color: red;
          background: blue;
        }

        background: red;

        .other-child[contenta] {
          color: green;
          background: yellow;
        }

        font-family: sans-serif;
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim nested selector with comma-separated child selectors',
        () {
      const css = '\n'
          '''
      .parent {
        color: blue;
        background: red;

        .child, .other-child {
          color: red;
          background: blue;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;
        background: red;

        .child[contenta], .other-child[contenta] {
          color: red;
          background: blue;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim nested selector targeting a direct descendant', () {
      const css = '\n'
          '''
      .parent {
        color: blue;
        background: red;

        > .child {
          color: red;
          background: blue;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;
        background: red;

        > .child[contenta] {
          color: red;
          background: blue;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim multiple levels of nested selectors', () {
      const css = '\n'
          '''
      .parent {
        color: blue;
        background: red;

        > .child {
          color: red;
          background: blue;

          > .grand-child {
            color: green;
            background: orange;

            .great-grand-child {
              color: orange;
              background: green;
            }
          }
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: blue;
        background: red;

        > .child[contenta] {
          color: red;
          background: blue;

          > .grand-child[contenta] {
            color: green;
            background: orange;

            .great-grand-child[contenta] {
              color: orange;
              background: green;
            }
          }
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim selectors nested in :host', () {
      const css = '\n'
          '''
      :host(.foo) {
        color: blue;
        background: red;

        .child {
          color: red;
          background: blue;
        }
      }
    ''';

      const expected = '\n'
          '''
      .foo[a-host] {
        color: blue;
        background: red;

        .child[contenta] {
          color: red;
          background: blue;
        }
      }
    ''';

      final result = shim(css, 'contenta', 'a-host');
      expect(result, equalsCss(expected));
    });

    test('should shim selectors nested in :host-context', () {
      const css = '\n'
          '''
      :host-context(.foo) {
        color: blue;
        background: red;

        .child {
          color: red;
          background: blue;
        }
      }
    ''';

      const expected = '\n'
          '''
      .foo[a-host], .foo [a-host] {
        color: blue;
        background: red;

        .child[contenta] {
          color: red;
          background: blue;
        }
      }
    ''';

      final result = shim(css, 'contenta', 'a-host');
      expect(result, equalsCss(expected));
    });

    test('should shim a selector with a nested media query', () {
      const css = '\n'
          '''
      .parent {
        color: red;

        @media (width >= 1024px) {
          color: blue;
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: red;

        @media (width >= 1024px) {
          color: blue;
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test('should shim a selector with a nested media query and an ampersand',
        () {
      const css = '\n'
          '''
      .parent {
        color: red;

        @media (width >= 1024px) {
          &.modifier {
            color: blue;
          }
        }
      }
    ''';

      const expected = '\n'
          '''
      .parent[contenta] {
        color: red;

        @media (width >= 1024px) {
          &.modifier[contenta] {
            color: blue;
          }
        }
      }
    ''';

      final result = shim(css, 'contenta');
      expect(result, equalsCss(expected));
    });

    test(
        'should disable encapsulation of nested selectors if the parent selector ends with ::ng-deep',
        () {
      expect(shim('.foo ::ng-deep { .bar { color: red; } }', 'contenta'),
          equalsCss('.foo[contenta] { .bar { color: red; } }'));

      expect(
        shim('.foo ::ng-deep { .bar { .baz { color: red; } } }', 'contenta'),
        equalsCss('.foo[contenta] { .bar { .baz { color: red; } } }'),
      );

      // TODO: decide how we want to support this.
      // More context: https://github.com/angular/angular/pull/69885/changes#r3708540973
      // expect(shim('.foo ::ng-deep, .baz { .bar { color: red; } }', 'contenta'),
      //     equalsCss('.foo[contenta] , .baz[contenta] { .bar { color: red; } }'));

      expect(
        shim('.foo { .bar ::ng-deep { .baz { color: red; } } }', 'contenta'),
        equalsCss('.foo[contenta] { .bar[contenta] { .baz { color: red; } } }'),
      );
    });

    test(
        'should disable encapsulation of nested selectors if the parent selector starts with ::ng-deep',
        () {
      expect(shim('::ng-deep .foo { .bar { color: red; } }', 'contenta'),
          equalsCss('.foo { .bar { color: red; } }'));

      expect(
          shim('::ng-deep .foo { .bar { .baz { color: red; } } }', 'contenta'),
          equalsCss('.foo { .bar { .baz { color: red; } } }'));

      // TODO: decide how we want to support this.
      // More context: https://github.com/angular/angular/pull/69885/changes#r3708540973
      // expect(shim('::ng-deep .foo, .baz { .bar { color: red; } }', 'contenta'),
      //     equalsCss('.foo, .baz[contenta] { .bar { color: red; } }'));

      expect(
        shim('.foo { ::ng-deep .bar { .baz { color: red; } } }', 'contenta'),
        equalsCss('.foo[contenta] { .bar { .baz { color: red; } } }'),
      );
    });

    test(
        'should disable encapsulation of nested selectors if the parent selector contains ::ng-deep in the middle of the selector',
        () {
      expect(shim('.foo ::ng-deep .bar { .baz { color: red; } }', 'contenta'),
          equalsCss('.foo[contenta] .bar { .baz { color: red; } }'));
    });

    test('should not let a previous ::ng-deep rule affect the next one', () {
      // An empty rule body leaves nothing to reset the global regex's `lastIndex`.
      expect(
        shim('.foo ::ng-deep .bar {}\n::ng-deep .baz { .qux { color: red; } }',
            'contenta'),
        equalsCss('.foo[contenta] .bar {} .baz { .qux { color: red; } }'),
      );
    });
  });
}
