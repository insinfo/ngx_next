// Ported from angular/packages/compiler/test/shadow_css/host_and_host_context_spec.ts
//
// Note: TS template literals that start with a newline are written as
// `'\n' '''...` because Dart drops the first line of a multi-line string
// literal when it is empty.

import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('ShadowCss, :host and :host-context', () {
    group(':host', () {
      test('should handle no context', () {
        expect(
            shim(':host {}', 'contenta', 'a-host'), equalsCss('[a-host] {}'));
      });

      test('should handle tag selector', () {
        expect(shim(':host(ul) {}', 'contenta', 'a-host'),
            equalsCss('ul[a-host] {}'));
      });

      test('should handle class selector', () {
        expect(shim(':host(.x) {}', 'contenta', 'a-host'),
            equalsCss('.x[a-host] {}'));
      });

      test('should handle attribute selector', () {
        expect(shim(':host([a="b"]) {}', 'contenta', 'a-host'),
            equalsCss('[a="b"][a-host] {}'));
        expect(shim(':host([a=b]) {}', 'contenta', 'a-host'),
            equalsCss('[a=b][a-host] {}'));
      });

      test('should handle attribute and next operator without spaces', () {
        expect(shim(':host[foo]>div {}', 'contenta', 'a-host'),
            equalsCss('[foo][a-host] > div[contenta] {}'));
      });

      // we know that the following test doesn't pass
      // the host attribute is added before the space
      // We advise to a more simple class name that doesn't require escaping
      test(
        'should handle host with escaped class selector',
        () {
          // here we're looking to shim :host.prüfung (an escaped ü is replaced by "\\fc ")
          expect(shim(':host.pr\\fc fung {}', 'contenta', 'a-host'),
              '.pr\\fc fung[a-host] {}');
        },
        skip: 'xit upstream: known not to pass',
      );

      test('should handle compound class selectors', () {
        expect(shim(':host(.a.b) {}', 'contenta', 'a-host'),
            equalsCss('.a.b[a-host] {}'));
      });

      test(
          'should ignore :host with a selector list containing top-level commas',
          () {
        expect(shim(':host(.a, .b) {}', 'contenta', 'a-host'),
            equalsCss('[contenta]:host(.a, .b) {}'));
        expect(
          shim('.outer :host(.a, .b) .inner {}', 'contenta', 'a-host'),
          equalsCss(
              '.outer[contenta] [contenta]:host(.a, .b) .inner[contenta] {}'),
        );
      });

      test('should handle pseudo selectors', () {
        expect(shim(':host(:before) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:before {}'));
        expect(shim(':host:before {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:before {}'));
        expect(shim(':host:nth-child(8n+1) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:nth-child(8n+1) {}'));
        expect(
            shim(
                ':host(:nth-child(3n of :not(p, a))) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:nth-child(3n of :not(p, a)) {}'));
        expect(shim(':host:nth-of-type(8n+1) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:nth-of-type(8n+1) {}'));
        expect(shim(':host(.class):before {}', 'contenta', 'a-host'),
            equalsCss('.class[a-host]:before {}'));
        expect(shim(':host.class:before {}', 'contenta', 'a-host'),
            equalsCss('.class[a-host]:before {}'));
        expect(shim(':host(:not(p)):before {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not(p):before {}'));
        expect(shim(':host(:not(:has(p))) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not(:has(p)) {}'));
        expect(shim(':host:not(:host.foo) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not([a-host].foo) {}'));
        expect(shim(':host:not(.foo:host) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not(.foo[a-host]) {}'));
        expect(shim(':host:not(:host.foo, :host.bar) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not([a-host].foo, .bar[a-host]) {}'));
        expect(
            shim(':host:not(:host.foo, .bar :host) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not([a-host].foo, .bar [a-host]) {}'));
        expect(shim(':host:not(.foo, .bar) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not(.foo, .bar) {}'));
        expect(shim(':host:not(:has(p, a)) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not(:has(p, a)) {}'));
        expect(shim(':host(:not(.foo, .bar)) {}', 'contenta', 'a-host'),
            equalsCss('[a-host]:not(.foo, .bar) {}'));
        expect(
            shim(':host:has(> child-element:not(.foo)) {}', 'contenta',
                'a-host'),
            equalsCss('[a-host]:has(> child-element:not(.foo)) {}'));
      });

      // see b/63672152
      test('should handle unexpected selectors in the most reasonable way', () {
        expect(shim('cmp:host {}', 'contenta', 'a-host'),
            equalsCss('cmp[a-host] {}'));
        expect(shim('cmp:host >>> {}', 'contenta', 'a-host'),
            equalsCss('cmp[a-host] {}'));
        expect(shim('cmp:host child {}', 'contenta', 'a-host'),
            equalsCss('cmp[a-host] child[contenta] {}'));
        expect(shim('cmp:host >>> child {}', 'contenta', 'a-host'),
            equalsCss('cmp[a-host] child {}'));
        expect(shim('cmp :host {}', 'contenta', 'a-host'),
            equalsCss('cmp [a-host] {}'));
        expect(shim('cmp :host >>> {}', 'contenta', 'a-host'),
            equalsCss('cmp [a-host] {}'));
        expect(shim('cmp :host child {}', 'contenta', 'a-host'),
            equalsCss('cmp [a-host] child[contenta] {}'));
        expect(shim('cmp :host >>> child {}', 'contenta', 'a-host'),
            equalsCss('cmp [a-host] child {}'));
      });

      test('should support newlines in the same selector and content ', () {
        const selector = '''.foo:not(
        :host) {
          background-color:
            green;
      }''';
        expect(
          shim(selector, 'contenta', 'a-host'),
          equalsCss('.foo[contenta]:not( [a-host]) { background-color:green;}'),
        );
      });
    });

    group(':host-context', () {
      test('should transform :host-context with pseudo selectors', () {
        expect(
          shim(':host-context(backdrop:not(.borderless)) .backdrop {}',
              'contenta', 'hosta'),
          equalsCss(
            'backdrop:not(.borderless)[hosta] .backdrop[contenta], backdrop:not(.borderless) [hosta] .backdrop[contenta] {}',
          ),
        );
        expect(shim(':where(:host-context(backdrop)) {}', 'contenta', 'hosta'),
            equalsCss(':where(backdrop[hosta]), :where(backdrop [hosta]) {}'));
        expect(
          shim(':where(:host-context(outer1)) :host(bar) {}', 'contenta',
              'hosta'),
          equalsCss(':where(outer1) bar[hosta] {}'),
        );
        expect(
          shim(':where(:host-context(.one)) :where(:host-context(.two)) {}',
              'contenta', 'a-host'),
          equalsCss(
            ':where(.one.two[a-host]), ' // `one` and `two` both on the host
            ':where(.one.two [a-host]), ' // `one` and `two` are both on the same ancestor
            ':where(.one .two[a-host]), ' // `one` is an ancestor and `two` is on the host
            ':where(.one .two [a-host]), ' // `one` and `two` are both ancestors (in that order)
            ':where(.two .one[a-host]), ' // `two` is an ancestor and `one` is on the host
            ':where(.two .one [a-host])' // `two` and `one` are both ancestors (in that order)
            ' {}',
          ),
        );
        expect(
          shim(':where(:host-context(backdrop)) .foo ~ .bar {}', 'contenta',
              'hosta'),
          equalsCss(
            ':where(backdrop[hosta]) .foo[contenta] ~ .bar[contenta], :where(backdrop [hosta]) .foo[contenta] ~ .bar[contenta] {}',
          ),
        );
        expect(
          shim(':where(:host-context(backdrop)) :host {}', 'contenta', 'hosta'),
          equalsCss(':where(backdrop) [hosta] {}'),
        );
        expect(
          shim('div:where(:host-context(backdrop)) :host {}', 'contenta',
              'hosta'),
          equalsCss('div:where(backdrop) [hosta] {}'),
        );
      });

      test('should transform :host-context with nested pseudo selectors', () {
        expect(
          shim(':host-context(:where(.foo:not(.bar))) {}', 'contenta', 'hosta'),
          equalsCss(
              ':where(.foo:not(.bar))[hosta], :where(.foo:not(.bar)) [hosta] {}'),
        );
        expect(
          shim(':host-context(:is(.foo:not(.bar))) {}', 'contenta', 'hosta'),
          equalsCss(
              ':is(.foo:not(.bar))[hosta], :is(.foo:not(.bar)) [hosta] {}'),
        );
        expect(
          shim(':host-context(:where(.foo:not(.bar, .baz))) .inner {}',
              'contenta', 'hosta'),
          equalsCss(
            ':where(.foo:not(.bar, .baz))[hosta] .inner[contenta], :where(.foo:not(.bar, .baz)) [hosta] .inner[contenta] {}',
          ),
        );
      });

      test('should handle tag selector', () {
        expect(shim(':host-context(div) {}', 'contenta', 'a-host'),
            equalsCss('div[a-host], div [a-host] {}'));
        expect(
            shim(':host-context(ul) > .y {}', 'contenta', 'a-host'),
            equalsCss(
                'ul[a-host] > .y[contenta], ul [a-host] > .y[contenta] {}'));
      });

      test('should handle class selector', () {
        expect(shim(':host-context(.x) {}', 'contenta', 'a-host'),
            equalsCss('.x[a-host], .x [a-host] {}'));

        expect(
            shim(':host-context(.x) > .y {}', 'contenta', 'a-host'),
            equalsCss(
                '.x[a-host] > .y[contenta], .x [a-host] > .y[contenta] {}'));
      });

      test('should handle attribute selector', () {
        expect(shim(':host-context([a="b"]) {}', 'contenta', 'a-host'),
            equalsCss('[a="b"][a-host], [a="b"] [a-host] {}'));
        expect(shim(':host-context([a=b]) {}', 'contenta', 'a-host'),
            equalsCss('[a=b][a-host], [a=b] [a-host] {}'));
      });

      test('should handle multiple :host-context() selectors', () {
        expect(
          shim(':host-context(.one):host-context(.two) {}', 'contenta',
              'a-host'),
          equalsCss(
            '.one.two[a-host], ' // `one` and `two` both on the host
            '.one.two [a-host], ' // `one` and `two` are both on the same ancestor
            '.one .two[a-host], ' // `one` is an ancestor and `two` is on the host
            '.one .two [a-host], ' // `one` and `two` are both ancestors (in that order)
            '.two .one[a-host], ' // `two` is an ancestor and `one` is on the host
            '.two .one [a-host]' // `two` and `one` are both ancestors (in that order)
            ' {}',
          ),
        );

        expect(
          shim(':host-context(.X):host-context(.Y):host-context(.Z) {}',
              'contenta', 'a-host'),
          equalsCss(
            '.X.Y.Z[a-host], '
            '.X.Y.Z [a-host], '
            '.X.Y .Z[a-host], '
            '.X.Y .Z [a-host], '
            '.X.Z .Y[a-host], '
            '.X.Z .Y [a-host], '
            '.X .Y.Z[a-host], '
            '.X .Y.Z [a-host], '
            '.X .Y .Z[a-host], '
            '.X .Y .Z [a-host], '
            '.X .Z .Y[a-host], '
            '.X .Z .Y [a-host], '
            '.Y.Z .X[a-host], '
            '.Y.Z .X [a-host], '
            '.Y .Z .X[a-host], '
            '.Y .Z .X [a-host], '
            '.Z .Y .X[a-host], '
            '.Z .Y .X [a-host] '
            '{}',
          ),
        );
      });

      // This test is checking that the result is backward compatible with previous behavior.
      // Arguably it should actually be an error that should be reported.
      test('should handle :host-context with no ancestor selectors', () {
        expect(shim(':host-context .inner {}', 'contenta', 'a-host'),
            equalsCss('[contenta]:host-context .inner[contenta] {}'));
        expect(shim(':host-context() .inner {}', 'contenta', 'a-host'),
            equalsCss('[contenta]:host-context() .inner[contenta] {}'));
        expect(shim(':host-context :host-context(.a) {}', 'contenta', 'host-a'),
            equalsCss(':host-context .a[host-a], .a [host-a] {}'));
      });

      // More than one selector such as this is not valid as part of the :host-context spec.
      // This test is checking that the result is backward compatible with previous behavior.
      // Arguably it should actually be an error that should be reported.
      test('should handle selectors', () {
        expect(
          shim(':host-context(.one,.two) .inner {}', 'contenta', 'a-host'),
          equalsCss(
            '.one[a-host] .inner[contenta], '
            '.one [a-host] .inner[contenta], '
            '.two[a-host] .inner[contenta], '
            '.two [a-host] .inner[contenta] '
            '{}',
          ),
        );
      });

      test('should handle :host-context with comma-separated child selector',
          () {
        expect(
          shim(':host-context(.foo) a:not(.a, .b) {}', 'contenta', 'a-host'),
          equalsCss(
              '.foo[a-host] a[contenta]:not(.a, .b), .foo [a-host] a[contenta]:not(.a, .b) {}'),
        );
        expect(
          shim(
            ':host-context(.foo) a:not([a], .b), .bar, :host-context(.baz) a:not([c], .d) {}',
            'contenta',
            'a-host',
          ),
          equalsCss(
            '.foo[a-host] a[contenta]:not([a], .b), .foo [a-host] a[contenta]:not([a], .b), '
            '.bar[contenta], .baz[a-host] a[contenta]:not([c], .d), '
            '.baz [a-host] a[contenta]:not([c], .d) {}',
          ),
        );
      });
    });

    group(':host-context and :host combination selector', () {
      test('should handle selectors on the same element', () {
        expect(
            shim(':host-context(div):host(.x) > .y {}', 'contenta', 'a-host'),
            equalsCss('div.x[a-host] > .y[contenta] {}'));
      });

      test('should handle no selector :host', () {
        // The second selector below should have a `[a-host]` attribute selector
        // attached to `.one`, current `:host-context` unwrapping logic doesn't
        // work correctly on prefixed selectors, see #58345.
        expect(shim(':host:host-context(.one) {}', 'contenta', 'a-host'),
            equalsCss('.one[a-host][a-host], .one [a-host] {}'));
        expect(shim(':host-context(.one) :host {}', 'contenta', 'a-host'),
            equalsCss('.one [a-host] {}'));
      });

      test('should handle selectors on different elements', () {
        expect(
            shim(':host-context(div) :host(.x) > .y {}', 'contenta', 'a-host'),
            equalsCss('div .x[a-host] > .y[contenta] {}'));

        expect(
          shim(':host-context(div) > :host(.x) > .y {}', 'contenta', 'a-host'),
          equalsCss('div > .x[a-host] > .y[contenta] {}'),
        );
      });

      test('should parse multiple rules containing :host-context and :host',
          () {
        const input = '\n'
            '''
            :host-context(outer1) :host(bar) {}
            :host-context(outer2) :host(foo) {}
        ''';
        expect(shim(input, 'contenta', 'a-host'),
            equalsCss('outer1 bar[a-host] {} ' 'outer2 foo[a-host] {}'));
      });
    });
  });
}
