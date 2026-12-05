// Ported from angular/packages/compiler/test/shadow_css/at_rules_spec.ts
//
// Note: TS template literals that start with a newline are written as
// `'\n' '''...` because Dart drops the first line of a multi-line string
// literal when it is empty.

import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('ShadowCss, at-rules', () {
    group('@media', () {
      test('should handle media rules with simple rules', () {
        const css =
            '@media screen and (max-width: 800px) {div {font-size: 50px;}} div {}';
        const expected =
            '@media screen and (max-width:800px) {div[contenta] {font-size:50px;}} div[contenta] {}';
        expect(shim(css, 'contenta'), equalsCss(expected));
      });

      test('should handle media rules with both width and height', () {
        const css =
            '@media screen and (max-width:800px, max-height:100%) {div {font-size:50px;}}';
        const expected =
            '@media screen and (max-width:800px, max-height:100%) {div[contenta] {font-size:50px;}}';
        expect(shim(css, 'contenta'), equalsCss(expected));
      });
    });

    group('@page', () {
      // @page rules use a special set of at-rules and selectors and they can't be scoped.
      // See: https://www.w3.org/TR/css-page-3
      test('should preserve @page rules', () {
        const contentAttr = 'contenta';
        const css = '\n'
            '''
        @page {
          margin-right: 4in;

          @top-left {
            content: "Hamlet";
          }

          @top-right {
            content: "Page " counter(page);
          }
        }

        @page main {
          margin-left: 4in;
        }

        @page :left {
          margin-left: 3cm;
          margin-right: 4cm;
        }

        @page :right {
          margin-left: 4cm;
          margin-right: 3cm;
        }
      ''';
        final result = shim(css, contentAttr);
        expect(result, equalsCss(css));
        expect(result, isNot(contains(contentAttr)));
      });

      test('should strip ::ng-deep and :host from within @page rules', () {
        expect(shim('@page { margin-right: 4in; }', 'contenta', 'h'),
            equalsCss('@page { margin-right:4in;}'));
        expect(
          shim('@page { ::ng-deep @top-left { content: "Hamlet";}}', 'contenta',
              'h'),
          equalsCss('@page { @top-left { content:"Hamlet";}}'),
        );
        expect(
          shim('@page { :host ::ng-deep @top-left { content:"Hamlet";}}',
              'contenta', 'h'),
          equalsCss('@page { @top-left { content:"Hamlet";}}'),
        );
      });
    });

    group('@supports', () {
      test('should handle support rules', () {
        const css = '@supports (display: flex) {section {display: flex;}}';
        const expected =
            '@supports (display:flex) {section[contenta] {display:flex;}}';
        expect(shim(css, 'contenta'), equalsCss(expected));
      });

      test('should strip ::ng-deep and :host from within @supports', () {
        expect(
          shim(
            '@supports (display: flex) { @font-face { :host ::ng-deep font-family{} } }',
            'contenta',
            'h',
          ),
          equalsCss('@supports (display:flex) { @font-face { font-family{}}}'),
        );
      });
    });

    group('@font-face', () {
      test('should strip ::ng-deep and :host from within @font-face', () {
        expect(shim('@font-face { font-family {} }', 'contenta', 'h'),
            equalsCss('@font-face { font-family {}}'));
        expect(shim('@font-face { ::ng-deep font-family{} }', 'contenta', 'h'),
            equalsCss('@font-face { font-family{}}'));
        expect(
          shim('@font-face { :host ::ng-deep font-family{} }', 'contenta', 'h'),
          equalsCss('@font-face { font-family{}}'),
        );
      });
    });

    group('@import', () {
      test('should pass through @import directives', () {
        const styleStr =
            '@import url("https://fonts.googleapis.com/css?family=Roboto");';
        final css = shim(styleStr, 'contenta');
        expect(css, equalsCss(styleStr));
      });

      test('should shim rules after @import', () {
        const styleStr = '@import url("a"); div {}';
        final css = shim(styleStr, 'contenta');
        expect(css, equalsCss('@import url("a"); div[contenta] {}'));
      });

      test('should shim rules with quoted content after @import', () {
        const styleStr =
            '@import url("a"); div {background-image: url("a.jpg"); color: red;}';
        final css = shim(styleStr, 'contenta');
        expect(
          css,
          equalsCss(
              '@import url("a"); div[contenta] {background-image:url("a.jpg"); color:red;}'),
        );
      });

      test(
          'should pass through @import directives whose URL contains colons and semicolons',
          () {
        const styleStr =
            '@import url("https://fonts.googleapis.com/css2?family=Roboto:wght@400;500&display=swap");';
        final css = shim(styleStr, 'contenta');
        expect(css, equalsCss(styleStr));
      });

      test(
          'should pass through @import that contains an unquoted URL with colons and semicolons',
          () {
        const styleStr =
            '@import url(https://fonts.googleapis.com/css2?family=Google+Sans:wght@400;500;700&display=swap);';
        final css = shim(styleStr, 'contenta');
        expect(css, equalsCss(styleStr));
      });

      test('should shim rules after @import with colons and semicolons', () {
        const styleStr =
            '@import url("https://fonts.googleapis.com/css2?family=Roboto:wght@400;500&display=swap"); div {}';
        final css = shim(styleStr, 'contenta');
        expect(
          css,
          equalsCss(
            '@import url("https://fonts.googleapis.com/css2?family=Roboto:wght@400;500&display=swap"); div[contenta] {}',
          ),
        );
      });
    });

    group('@container', () {
      test('should scope normal selectors inside an unnamed container rules',
          () {
        const css = '''@container max(max-width: 500px) {
               .item {
                 color: red;
               }
             }''';
        final result = shim(css, 'host-a');
        expect(
          result,
          equalsCss('\n'
              '''
        @container max(max-width: 500px) {
           .item[host-a] {
             color: red;
           }
         }'''),
        );
      });

      test('should scope normal selectors inside a named container rules', () {
        const css = '\n'
            '''
          @container container max(max-width: 500px) {
               .item {
                 color: red;
               }
          }''';
        final result = shim(css, 'host-a');
        // Note that for the time being we are not scoping the container name itself,
        // this is something that may or may not be done in the future depending
        // on how the css specs evolve. Currently as of Chrome 107 it looks like shadowDom
        // boundaries don't effect container queries (thus the scoping wouldn't be needed)
        // and this aspect of container queries seems to be still under active discussion:
        // https://github.com/w3c/csswg-drafts/issues/5984
        expect(
          result,
          equalsCss('\n'
              '''
        @container container max(max-width: 500px) {
          .item[host-a] {
            color: red;
          }
        }'''),
        );
      });
    });

    group('@scope', () {
      test(
          'should scope normal selectors inside a scope rule with scoping limits',
          () {
        const css = '\n'
            '''
          @scope (.media-object) to (.content > *) {
              img { border-radius: 50%; }
              .content { padding: 1em; }
          }''';
        final result = shim(css, 'host-a');
        expect(
          result,
          equalsCss('\n'
              '''
        @scope (.media-object) to (.content > *) {
          img[host-a] { border-radius: 50%; }
          .content[host-a] { padding: 1em; }
        }'''),
        );
      });

      test('should scope normal selectors inside a scope rule', () {
        const css = '\n'
            '''
          @scope (.light-scheme) {
              a { color: darkmagenta; }
          }''';
        final result = shim(css, 'host-a');
        expect(
          result,
          equalsCss('\n'
              '''
        @scope (.light-scheme) {
          a[host-a] { color: darkmagenta; }
        }'''),
        );
      });
    });

    group('@document', () {
      test('should handle document rules', () {
        const css = '@document url(http://www.w3.org/) {div {font-size:50px;}}';
        const expected =
            '@document url(http://www.w3.org/) {div[contenta] {font-size:50px;}}';
        expect(shim(css, 'contenta'), equalsCss(expected));
      });
    });

    group('@layer', () {
      test('should handle layer rules', () {
        const css = '@layer utilities {section {display: flex;}}';
        const expected = '@layer utilities {section[contenta] {display:flex;}}';
        expect(shim(css, 'contenta'), equalsCss(expected));
      });
    });

    group('@starting-style', () {
      test('should scope normal selectors inside a starting-style rule', () {
        const css = '\n'
            '''
          @starting-style {
              img { border-radius: 50%; }
              .content { padding: 1em; }
          }''';
        final result = shim(css, 'host-a');
        expect(
          result,
          equalsCss('\n'
              '''
        @starting-style {
          img[host-a] { border-radius: 50%; }
          .content[host-a] { padding: 1em; }
        }'''),
        );
      });
    });
  });
}
