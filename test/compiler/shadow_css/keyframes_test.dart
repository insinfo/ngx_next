// Ported from angular/packages/compiler/test/shadow_css/keyframes_spec.ts
//
// Note: TS template literals that start with a newline are written as
// `'\n' '''...` because Dart drops the first line of a multi-line string
// literal when it is empty.

import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('ShadowCss, keyframes and animations', () {
    test('should scope keyframes rules', () {
      const css = '@keyframes foo {0% {transform:translate(-50%) scaleX(0);}}';
      const expected =
          '@keyframes host-a_foo {0% {transform:translate(-50%) scaleX(0);}}';
      expect(shim(css, 'host-a'), expected);
    });

    test('should scope -webkit-keyframes rules', () {
      const css =
          '@-webkit-keyframes foo {0% {-webkit-transform:translate(-50%) scaleX(0);}} ';
      const expected =
          '@-webkit-keyframes host-a_foo {0% {-webkit-transform:translate(-50%) scaleX(0);}}';
      expect(shim(css, 'host-a'), expected);
    });

    test('should scope animations using local keyframes identifiers', () {
      const css = '\n'
          '''
        button {
            animation: foo 10s ease;
        }
        @keyframes foo {
            0% {
            transform: translate(-50%) scaleX(0);
            }
        }
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('animation: host-a_foo 10s ease;'));
    });

    test('should not scope animations using non-local keyframes identifiers',
        () {
      const css = '\n'
          '''
        button {
            animation: foo 10s ease;
        }
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('animation: foo 10s ease;'));
    });

    test('should scope animation-names using local keyframes identifiers', () {
      const css = '\n'
          '''
        button {
            animation-name: foo;
        }
        @keyframes foo {
            0% {
            transform: translate(-50%) scaleX(0);
            }
        }
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('animation-name: host-a_foo;'));
    });

    test(
        'should not scope animation-names using non-local keyframes identifiers',
        () {
      const css = '\n'
          '''
        button {
            animation-name: foo;
        }
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('animation-name: foo;'));
    });

    test('should handle (scope or not) multiple animation-names', () {
      const css = '\n'
          '''
        button {
            animation-name: foo, bar,baz, qux , quux ,corge ,grault ,garply, waldo;
        }
        @keyframes foo {}
        @keyframes baz {}
        @keyframes quux {}
        @keyframes grault {}
        @keyframes waldo {}''';
      final result = shim(css, 'host-a');
      const animationNames = [
        'host-a_foo',
        ' bar',
        'host-a_baz',
        ' qux ',
        ' host-a_quux ',
        'corge ',
        'host-a_grault ',
        'garply',
        ' host-a_waldo',
      ];
      final expected = 'animation-name: ${animationNames.join(',')};';
      expect(result, contains(expected));
    });

    test(
        'should handle (scope or not) multiple animation-names defined over multiple lines',
        () {
      const css = '\n'
          '''
        button {
            animation-name: foo,
                            bar,baz,
                            qux ,
                            quux ,
                            grault,
                            garply, waldo;
        }
        @keyframes foo {}
        @keyframes baz {}
        @keyframes quux {}
        @keyframes grault {}''';
      final result = shim(css, 'host-a');
      for (final scoped in ['foo', 'baz', 'quux', 'grault']) {
        expect(result, contains('host-a_$scoped'));
      }
      for (final nonScoped in ['bar', 'qux', 'garply', 'waldo']) {
        expect(result, contains(nonScoped));
        expect(result, isNot(contains('host-a_$nonScoped')));
      }
    });

    test(
        'should handle (scope or not) animation definition containing some names which do not have a preceding space',
        () {
      const componentVariable = '%COMP%';
      const hostAttr = '_nghost-$componentVariable';
      const contentAttr = '_ngcontent-$componentVariable';
      const css = '''.test {
      animation:my-anim 1s,my-anim2 2s, my-anim3 3s,my-anim4 4s;
    }

    @keyframes my-anim {
      0% {color: red}
      100% {color: blue}
    }

    @keyframes my-anim2 {
      0% {font-size: 1em}
      100% {font-size: 1.2em}
    }
    ''';
      final result = shim(css, contentAttr, hostAttr);
      final animationLineMatch = RegExp(r'animation:[^;]+;').firstMatch(result);
      var animationLine = '';
      if (animationLineMatch != null) {
        animationLine = animationLineMatch[0]!;
      }
      for (final scoped in ['my-anim', 'my-anim2']) {
        expect(animationLine, contains('_ngcontent-%COMP%_$scoped'));
      }
      for (final nonScoped in ['my-anim3', 'my-anim4']) {
        expect(animationLine, contains(nonScoped));
        expect(animationLine, isNot(contains('_ngcontent-%COMP%_$nonScoped')));
      }
    });

    test(
        'should handle (scope or not) multiple animation definitions in a single declaration',
        () {
      const css = '\n'
          '''
        div {
            animation: 1s ease foo, 2s bar infinite, forwards baz 3s;
        }

        p {
            animation: 1s "foo", 2s "bar";
        }

        span {
            animation: .5s ease 'quux',
                        1s foo infinite, forwards "baz'" 1.5s,
                        2s bar;
        }

        button {
            animation: .5s bar,
                        1s foo 0.3s, 2s quux;
        }

        @keyframes bar {}
        @keyframes quux {}
        @keyframes "baz'" {}''';
      final result = shim(css, 'host-a');
      expect(
          result,
          contains(
              'animation: 1s ease foo, 2s host-a_bar infinite, forwards baz 3s;'));
      expect(result, contains('animation: 1s "foo", 2s "host-a_bar";'));
      expect(
          result,
          contains('\n'
              '''
            animation: .5s host-a_bar,
                        1s foo 0.3s, 2s host-a_quux;'''));
      expect(
          result,
          contains('\n'
              '''
            animation: .5s ease 'host-a_quux',
                        1s foo infinite, forwards "host-a_baz'" 1.5s,
                        2s host-a_bar;'''));
    });

    test(
        "should not modify css variables ending with 'animation' even if they reference a local keyframes identifier",
        () {
      const css = '\n'
          '''
        button {
            --variable-animation: foo;
        }
        @keyframes foo {}''';
      final result = shim(css, 'host-a');
      expect(result, contains('--variable-animation: foo;'));
    });

    test(
        "should not modify css variables ending with 'animation-name' even if they reference a local keyframes identifier",
        () {
      const css = '\n'
          '''
        button {
            --variable-animation-name: foo;
        }
        @keyframes foo {}''';
      final result = shim(css, 'host-a');
      expect(result, contains('--variable-animation-name: foo;'));
    });

    test(
        'should maintain the spacing when handling (scoping or not) keyframes and animations',
        () {
      const css = '\n'
          '''
        div {
            animation-name : foo;
            animation:  5s bar   1s backwards;
            animation : 3s baz ;
            animation-name:foobar ;
            animation:1s "foo" ,   2s "bar",3s "quux";
        }

        @-webkit-keyframes  bar {}
        @keyframes foobar  {}
        @keyframes quux {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('animation-name : foo;'));
      expect(result, contains('animation:  5s host-a_bar   1s backwards;'));
      expect(result, contains('animation : 3s baz ;'));
      expect(result, contains('animation-name:host-a_foobar ;'));
      expect(result, contains('@-webkit-keyframes  host-a_bar {}'));
      expect(result, contains('@keyframes host-a_foobar  {}'));
      expect(result,
          contains('animation:1s "foo" ,   2s "host-a_bar",3s "host-a_quux"'));
    });

    test(
        'should correctly process animations defined without any prefixed space',
        () {
      var css =
          '.test{display: flex;animation:foo 1s forwards;} @keyframes foo {}';
      var expected =
          '.test[host-a]{display: flex;animation:host-a_foo 1s forwards;} @keyframes host-a_foo {}';
      expect(shim(css, 'host-a'), expected);
      css = '.test{animation:foo 2s forwards;} @keyframes foo {}';
      expected =
          '.test[host-a]{animation:host-a_foo 2s forwards;} @keyframes host-a_foo {}';
      expect(shim(css, 'host-a'), expected);
      css =
          'button {display: block;animation-name: foobar;} @keyframes foobar {}';
      expected =
          'button[host-a] {display: block;animation-name: host-a_foobar;} @keyframes host-a_foobar {}';
      expect(shim(css, 'host-a'), expected);
    });

    test(
        'should correctly process keyframes defined without any prefixed space',
        () {
      var css =
          '.test{display: flex;animation:bar 1s forwards;}@keyframes bar {}';
      var expected =
          '.test[host-a]{display: flex;animation:host-a_bar 1s forwards;}@keyframes host-a_bar {}';
      expect(shim(css, 'host-a'), expected);
      css = '.test{animation:bar 2s forwards;}@-webkit-keyframes bar {}';
      expected =
          '.test[host-a]{animation:host-a_bar 2s forwards;}@-webkit-keyframes host-a_bar {}';
      expect(shim(css, 'host-a'), expected);
    });

    test(
        'should correctly process animations defined in minified rules nested in an at-rule',
        () {
      var css =
          '@keyframes foo {}@media screen{.test{animation:foo 1s forwards}}';
      var expected =
          '@keyframes host-a_foo {}@media screen{.test[host-a]{animation:host-a_foo 1s forwards}}';
      expect(shim(css, 'host-a'), expected);
      css =
          '@keyframes foo {}@supports (display:grid){.test{animation-name:foo}}';
      expected =
          '@keyframes host-a_foo {}@supports (display:grid){.test[host-a]{animation-name:host-a_foo}}';
      expect(shim(css, 'host-a'), expected);
    });

    test('should ignore keywords values when scoping local animations', () {
      const css = '\n'
          '''
        div {
            animation: inherit;
            animation: unset;
            animation: 3s ease reverse foo;
            animation: 5s foo 1s backwards;
            animation: none 1s foo;
            animation: .5s foo paused;
            animation: 1s running foo;
            animation: 3s linear 1s infinite running foo;
            animation: 5s foo ease;
            animation: 3s .5s infinite steps(3,end) foo;
            animation: 5s steps(9, jump-start) jump .5s;
            animation: 1s step-end steps;
        }

        @keyframes foo {}
        @keyframes inherit {}
        @keyframes unset {}
        @keyframes ease {}
        @keyframes reverse {}
        @keyframes backwards {}
        @keyframes none {}
        @keyframes paused {}
        @keyframes linear {}
        @keyframes running {}
        @keyframes end {}
        @keyframes jump {}
        @keyframes start {}
        @keyframes steps {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('animation: inherit;'));
      expect(result, contains('animation: unset;'));
      expect(result, contains('animation: 3s ease reverse host-a_foo;'));
      expect(result, contains('animation: 5s host-a_foo 1s backwards;'));
      expect(result, contains('animation: none 1s host-a_foo;'));
      expect(result, contains('animation: .5s host-a_foo paused;'));
      expect(result, contains('animation: 1s running host-a_foo;'));
      expect(result,
          contains('animation: 3s linear 1s infinite running host-a_foo;'));
      expect(result, contains('animation: 5s host-a_foo ease;'));
      expect(result,
          contains('animation: 3s .5s infinite steps(3,end) host-a_foo;'));
      expect(result,
          contains('animation: 5s steps(9, jump-start) host-a_jump .5s;'));
      expect(result, contains('animation: 1s step-end host-a_steps;'));
    });

    test('should handle the usage of quotes', () {
      const css = '\n'
          '''
        div {
            animation: 1.5s foo;
        }

        p {
            animation: 1s 'foz bar';
        }

        @keyframes 'foo' {}
        @keyframes "foz bar" {}
        @keyframes bar {}
        @keyframes baz {}
        @keyframes qux {}
        @keyframes quux {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains("@keyframes 'host-a_foo' {}"));
      expect(result, contains('@keyframes "host-a_foz bar" {}'));
      expect(result, contains('animation: 1.5s host-a_foo;'));
      expect(result, contains("animation: 1s 'host-a_foz bar';"));
    });

    test('should handle the usage of quotes containing escaped quotes', () {
      const css = '\n'
          '''
        div {
            animation: 1.5s "foo\\"bar";
        }

        p {
            animation: 1s 'bar\\' \\'baz';
        }

        button {
            animation-name: 'foz " baz';
        }

        @keyframes "foo\\"bar" {}
        @keyframes "bar' 'baz" {}
        @keyframes "foz \\" baz" {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('@keyframes "host-a_foo\\"bar" {}'));
      expect(result, contains('''@keyframes "host-a_bar' 'baz" {}'''));
      expect(result, contains('@keyframes "host-a_foz \\" baz" {}'));
      expect(result, contains('animation: 1.5s "host-a_foo\\"bar";'));
      expect(result, contains("animation: 1s 'host-a_bar\\' \\'baz';"));
      expect(result, contains('''animation-name: 'host-a_foz " baz';'''));
    });

    test(
        'should handle the usage of commas in multiple animation definitions in a single declaration',
        () {
      const css = '\n'
          '''
         button {
           animation: 1s "foo bar, baz", 2s 'qux quux';
         }

         div {
           animation: 500ms foo, 1s 'bar, baz', 1500ms bar;
         }

         p {
           animation: 3s "bar, baz", 3s 'foo, bar' 1s, 3s "qux quux";
         }

         @keyframes "qux quux" {}
         @keyframes "bar, baz" {}
       ''';
      final result = shim(css, 'host-a');
      expect(result, contains('@keyframes "host-a_qux quux" {}'));
      expect(result, contains('@keyframes "host-a_bar, baz" {}'));
      expect(result,
          contains('''animation: 1s "foo bar, baz", 2s 'host-a_qux quux';'''));
      expect(result,
          contains("animation: 500ms foo, 1s 'host-a_bar, baz', 1500ms bar;"));
      expect(
        result,
        contains(
            '''animation: 3s "host-a_bar, baz", 3s 'foo, bar' 1s, 3s "host-a_qux quux";'''),
      );
    });

    test(
        'should handle the usage of double quotes escaping in multiple animation definitions in a single declaration',
        () {
      const css = '\n'
          '''
        div {
            animation: 1s "foo", 1.5s "bar";
            animation: 2s "fo\\"o", 2.5s "bar";
            animation: 3s "foo\\"", 3.5s "bar", 3.7s "ba\\"r";
            animation: 4s "foo\\\\", 4.5s "bar", 4.7s "baz\\"";
            animation: 5s "fo\\\\\\"o", 5.5s "bar", 5.7s "baz\\"";
        }

        @keyframes "foo" {}
        @keyframes "fo\\"o" {}
        @keyframes 'foo"' {}
        @keyframes 'foo\\\\' {}
        @keyframes bar {}
        @keyframes "ba\\"r" {}
        @keyframes "fo\\\\\\"o" {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('@keyframes "host-a_foo" {}'));
      expect(result, contains('@keyframes "host-a_fo\\"o" {}'));
      expect(result, contains('''@keyframes 'host-a_foo"' {}'''));
      expect(result, contains("@keyframes 'host-a_foo\\\\' {}"));
      expect(result, contains('@keyframes host-a_bar {}'));
      expect(result, contains('@keyframes "host-a_ba\\"r" {}'));
      expect(result, contains('@keyframes "host-a_fo\\\\\\"o"'));
      expect(
          result, contains('animation: 1s "host-a_foo", 1.5s "host-a_bar";'));
      expect(result,
          contains('animation: 2s "host-a_fo\\"o", 2.5s "host-a_bar";'));
      expect(
        result,
        contains(
            'animation: 3s "host-a_foo\\"", 3.5s "host-a_bar", 3.7s "host-a_ba\\"r";'),
      );
      expect(
          result,
          contains(
              'animation: 4s "host-a_foo\\\\", 4.5s "host-a_bar", 4.7s "baz\\"";'));
      expect(
        result,
        contains(
            'animation: 5s "host-a_fo\\\\\\"o", 5.5s "host-a_bar", 5.7s "baz\\"";'),
      );
    });

    test(
        'should handle the usage of single quotes escaping in multiple animation definitions in a single declaration',
        () {
      const css = '\n'
          '''
        div {
            animation: 1s 'foo', 1.5s 'bar';
            animation: 2s 'fo\\'o', 2.5s 'bar';
            animation: 3s 'foo\\'', 3.5s 'bar', 3.7s 'ba\\'r';
            animation: 4s 'foo\\\\', 4.5s 'bar', 4.7s 'baz\\'';
            animation: 5s 'fo\\\\\\'o', 5.5s 'bar', 5.7s 'baz\\'';
        }

        @keyframes foo {}
        @keyframes 'fo\\'o' {}
        @keyframes 'foo\\'' {}
        @keyframes 'foo\\\\' {}
        @keyframes "bar" {}
        @keyframes 'ba\\'r' {}
        @keyframes "fo\\\\\\'o" {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('@keyframes host-a_foo {}'));
      expect(result, contains("@keyframes 'host-a_fo\\'o' {}"));
      expect(result, contains("@keyframes 'host-a_foo\\'' {}"));
      expect(result, contains("@keyframes 'host-a_foo\\\\' {}"));
      expect(result, contains('@keyframes "host-a_bar" {}'));
      expect(result, contains("@keyframes 'host-a_ba\\'r' {}"));
      expect(result, contains('''@keyframes "host-a_fo\\\\\\'o" {}'''));
      expect(
          result, contains("animation: 1s 'host-a_foo', 1.5s 'host-a_bar';"));
      expect(result,
          contains("animation: 2s 'host-a_fo\\'o', 2.5s 'host-a_bar';"));
      expect(
        result,
        contains(
            "animation: 3s 'host-a_foo\\'', 3.5s 'host-a_bar', 3.7s 'host-a_ba\\'r';"),
      );
      expect(
          result,
          contains(
              "animation: 4s 'host-a_foo\\\\', 4.5s 'host-a_bar', 4.7s 'baz\\'';"));
      expect(
          result,
          contains(
              "animation: 5s 'host-a_fo\\\\\\'o', 5.5s 'host-a_bar', 5.7s 'baz\\''"));
    });

    test(
        'should handle the usage of mixed single and double quotes escaping in multiple animation definitions in a single declaration',
        () {
      const css = '\n'
          '''
        div {
            animation: 1s 'f\\"oo', 1.5s "ba\\'r";
            animation: 2s "fo\\"\\"o", 2.5s 'b\\\\"ar';
            animation: 3s 'foo\\\\', 3.5s "b\\\\\\"ar", 3.7s 'ba\\'\\"\\'r';
            animation: 4s 'fo\\'o', 4.5s 'b\\"ar\\"', 4.7s "baz\\'";
        }

        @keyframes 'f"oo' {}
        @keyframes 'fo""o' {}
        @keyframes 'foo\\\\' {}
        @keyframes 'fo\\'o' {}
        @keyframes 'ba\\'r' {}
        @keyframes 'b\\\\"ar' {}
        @keyframes 'b\\\\\\"ar' {}
        @keyframes 'b"ar"' {}
        @keyframes 'ba\\'\\"\\'r' {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('''@keyframes 'host-a_f"oo' {}'''));
      expect(result, contains('''@keyframes 'host-a_fo""o' {}'''));
      expect(result, contains("@keyframes 'host-a_foo\\\\' {}"));
      expect(result, contains("@keyframes 'host-a_fo\\'o' {}"));
      expect(result, contains("@keyframes 'host-a_ba\\'r' {}"));
      expect(result, contains('''@keyframes 'host-a_b\\\\"ar' {}'''));
      expect(result, contains('''@keyframes 'host-a_b\\\\\\"ar' {}'''));
      expect(result, contains('''@keyframes 'host-a_b"ar"' {}'''));
      expect(result, contains('''@keyframes 'host-a_ba\\'\\"\\'r' {}'''));
      expect(result,
          contains('''animation: 1s 'host-a_f\\"oo', 1.5s "host-a_ba\\'r";'''));
      expect(
          result,
          contains(
              '''animation: 2s "host-a_fo\\"\\"o", 2.5s 'host-a_b\\\\"ar';'''));
      expect(
        result,
        contains(
            '''animation: 3s 'host-a_foo\\\\', 3.5s "host-a_b\\\\\\"ar", 3.7s 'host-a_ba\\'\\"\\'r';'''),
      );
      expect(
        result,
        contains(
            '''animation: 4s 'host-a_fo\\'o', 4.5s 'host-a_b\\"ar\\"', 4.7s "baz\\'";'''),
      );
    });

    test('should handle the usage of commas inside quotes', () {
      const css = '\n'
          '''
        div {
            animation: 3s 'bar,, baz';
        }

        p {
            animation-name: "bar,, baz", foo,'ease, linear , inherit', bar;
        }

        @keyframes 'foo' {}
        @keyframes 'bar,, baz' {}
        @keyframes 'ease, linear , inherit' {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains("@keyframes 'host-a_bar,, baz' {}"));
      expect(result, contains("animation: 3s 'host-a_bar,, baz';"));
      expect(
        result,
        contains(
            '''animation-name: "host-a_bar,, baz", host-a_foo,'host-a_ease, linear , inherit', bar;'''),
      );
    });

    test('should not ignore animation keywords when they are inside quotes',
        () {
      const css = '\n'
          '''
        div {
            animation: 3s 'unset';
        }

        button {
            animation: 5s "forwards" 1s forwards;
        }

        @keyframes unset {}
        @keyframes forwards {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('@keyframes host-a_unset {}'));
      expect(result, contains('@keyframes host-a_forwards {}'));
      expect(result, contains("animation: 3s 'host-a_unset';"));
      expect(result, contains('animation: 5s "host-a_forwards" 1s forwards;'));
    });

    test('should handle css functions correctly', () {
      const css = '\n'
          '''
        div {
            animation: foo 0.5s alternate infinite cubic-bezier(.17, .67, .83, .67);
        }

        button {
            animation: calc(2s / 2) calc;
        }

        @keyframes foo {}
        @keyframes cubic-bezier {}
        @keyframes calc {}
        ''';
      final result = shim(css, 'host-a');
      expect(result, contains('@keyframes host-a_cubic-bezier {}'));
      expect(result, contains('@keyframes host-a_calc {}'));
      expect(
        result,
        contains(
            'animation: host-a_foo 0.5s alternate infinite cubic-bezier(.17, .67, .83, .67);'),
      );
      expect(result, contains('animation: calc(2s / 2) host-a_calc;'));
    });
  });
}
