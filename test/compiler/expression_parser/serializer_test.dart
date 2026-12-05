// Ported from angular/packages/compiler/test/expression_parser/serializer_spec.ts

import 'package:ngx_next/src/compiler/expression_parser/expression_parser.dart'
    as expr;
import 'package:test/test.dart';

import 'utils/span.dart';

final _parser = expr.Parser(expr.Lexer());

expr.ASTWithSource parse(String expression) {
  return _parser.parseBinding(
      expression, getFakeSpan(), /* absoluteOffset */ 0);
}

expr.ASTWithSource parseAction(String expression) {
  return _parser.parseAction(expression, getFakeSpan(), /* absoluteOffset */ 0);
}

void main() {
  group('serializer', () {
    group('serialize', () {
      test('serializes unary plus', () {
        expect(expr.serialize(parse(' + 1234 ')), '+1234');
      });

      test('serializes unary negative', () {
        expect(expr.serialize(parse(' - 1234 ')), '-1234');
      });

      test('serializes binary operations', () {
        expect(expr.serialize(parse(' 1234   +   4321 ')), '1234 + 4321');
      });

      test('serializes exponentiation', () {
        expect(expr.serialize(parse(' 1  *  2  **  3 ')), '1 * 2 ** 3');
      });

      test('serializes chains', () {
        expect(expr.serialize(parseAction(' 1234;   4321 ')), '1234; 4321');
      });

      test('serializes conditionals', () {
        expect(expr.serialize(parse(' cond   ?   1234   :   4321 ')),
            'cond ? 1234 : 4321');
      });

      test('serializes `this`', () {
        expect(expr.serialize(parse(' this ')), 'this');
      });

      test('serializes keyed reads', () {
        expect(expr.serialize(parse(' foo   [bar] ')), 'foo[bar]');
      });

      test('serializes keyed write', () {
        expect(
            expr.serialize(parse(' foo   [bar]   =   baz ')), 'foo[bar] = baz');
      });

      test('serializes array literals', () {
        expect(expr.serialize(parse(' [   foo,   bar,   baz   ] ')),
            '[foo, bar, baz]');
      });

      test('serializes object literals', () {
        expect(
          expr.serialize(parse(' {   foo:   bar,   baz:   test   } ')),
          '{foo: bar, baz: test}',
        );
      });

      test('serializes primitives', () {
        expect(expr.serialize(parse(" 'test' ")), "'test'");
        expect(expr.serialize(parse(' "test" ')), "'test'");
        expect(expr.serialize(parse(' true ')), 'true');
        expect(expr.serialize(parse(' false ')), 'false');
        expect(expr.serialize(parse(' 1234 ')), '1234');
        expect(expr.serialize(parse(' 1.5 ')), '1.5');
        expect(expr.serialize(parse(' 1.0 ')), '1');
        expect(expr.serialize(parse(' null ')), 'null');
        expect(expr.serialize(parse(' undefined ')), 'undefined');
      });

      test('escapes string literals', () {
        expect(expr.serialize(parse(r" 'Hello, \'World\'...' ")),
            r"'Hello, \'World\'...'");
        expect(expr.serialize(parse(r""" 'Hello, \"World\"...' """)),
            '\'Hello, "World"...\'');
      });

      test('serializes pipes', () {
        expect(expr.serialize(parse(' foo   |   pipe ')), 'foo | pipe');
      });

      test('serializes not prefixes and non-null assertions', () {
        expect(expr.serialize(parse(' !   foo ')), '!foo');
        expect(expr.serialize(parse(' foo   ! ')), 'foo!');
      });

      test('serializes property reads and writes', () {
        expect(expr.serialize(parse(' foo   .   bar ')), 'foo.bar');
        expect(expr.serialize(parseAction(' foo   .   bar   =   baz ')),
            'foo.bar = baz');
      });

      test('serializes safe property and keyed reads', () {
        expect(expr.serialize(parse(' foo   ?.   bar ')), 'foo?.bar');
        expect(expr.serialize(parse(' foo   ?.   [   bar   ] ')), 'foo?.[bar]');
      });

      test('serializes calls', () {
        expect(expr.serialize(parse(' foo   (   ) ')), 'foo()');
        expect(expr.serialize(parse(' foo   (   bar   ) ')), 'foo(bar)');
        expect(expr.serialize(parse(' foo   (   bar   ,   ) ')), 'foo(bar, )');
        expect(expr.serialize(parse(' foo   (   bar   ,   baz   ) ')),
            'foo(bar, baz)');
      });

      test('serializes safe calls', () {
        expect(expr.serialize(parse(' foo   ?.   (   ) ')), 'foo?.()');
        expect(expr.serialize(parse(' foo   ?.   (   bar   ,   baz   ) ')),
            'foo?.(bar, baz)');
      });

      test('serializes void, in and instanceof expressions', () {
        expect(expr.serialize(parse(' void   0 ')), 'void 0');
        expect(expr.serialize(parse(' foo   in   bar ')), 'foo in bar');
        expect(expr.serialize(parse(' foo   instanceof   Bar ')),
            'foo instanceof Bar');
      });

      test('should serialize prefix and postfix increment and decrement', () {
        expect(expr.serialize(parseAction(' ++ foo ')), '++foo');
        expect(expr.serialize(parseAction(' -- foo ')), '--foo');
        expect(expr.serialize(parseAction(' foo ++ ')), 'foo++');
        expect(expr.serialize(parseAction(' foo -- ')), 'foo--');
      });

      test('should separate unary operators next to each other', () {
        expect(expr.serialize(parseAction(' + ++foo ')), '+ ++foo');
        expect(expr.serialize(parseAction(' - --foo ')), '- --foo');
      });

      test('serializes template literals, regexes, spreads and arrow functions',
          () {
        expect(expr.serialize(parse(r' tag`a ${ b } c` ')), r'tag`a ${b} c`');
        expect(expr.serialize(parse(' /ab+c/gi ')), '/ab+c/gi');
        expect(expr.serialize(parse(' [ 1 , ...foo ] ')), '[1, ...foo]');
        expect(expr.serialize(parse(' { ...foo , "a" : 1 } ')),
            "{...: foo, 'a': 1}");
        expect(
            expr.serialize(parse(' ( a , b ) => a + b ')), '(a, b) => a + b');
        expect(expr.serialize(parse(' ( a ) ')), '(a)');
      });
    });
  });
}
