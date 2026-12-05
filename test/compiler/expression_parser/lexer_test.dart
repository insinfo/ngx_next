// Ported from angular/packages/compiler/test/expression_parser/lexer_spec.ts

import 'package:ngx_next/src/compiler/expression_parser/lexer.dart';
import 'package:test/test.dart';

List<Token> lex(String text) {
  return Lexer().tokenize(text);
}

void expectToken(Token token, int index, int end) {
  expect(token.index, index);
  expect(token.end, end);
}

void expectCharacterToken(Token token, int index, int end, String character) {
  expect(character.length, 1);
  expectToken(token, index, end);
  expect(token.isCharacter(character.codeUnitAt(0)), isTrue);
}

void expectOperatorToken(Token token, int index, int end, String operator) {
  expectToken(token, index, end);
  expect(token.isOperator(operator), isTrue,
      reason: 'expected operator $operator, got $token');
}

void expectNumberToken(Token token, int index, int end, num n) {
  expectToken(token, index, end);
  expect(token.isNumber(), isTrue);
  expect(token.toNumber(), n);
}

void expectStringToken(
    Token token, int index, int end, String str, StringTokenKind kind) {
  expectToken(token, index, end);
  expect(token.isString(), isTrue);
  expect((token as StringToken).kind, kind);
  expect(token.toString(), str);
}

void expectIdentifierToken(Token token, int index, int end, String identifier) {
  expectToken(token, index, end);
  expect(token.isIdentifier(), isTrue);
  expect(token.toString(), identifier);
}

void expectPrivateIdentifierToken(
    Token token, int index, int end, String identifier) {
  expectToken(token, index, end);
  expect(token.isPrivateIdentifier(), isTrue);
  expect(token.toString(), identifier);
}

void expectKeywordToken(Token token, int index, int end, String keyword) {
  expectToken(token, index, end);
  expect(token.isKeyword(), isTrue);
  expect(token.toString(), keyword);
}

void expectErrorToken(Token token, int index, int end, String message) {
  expectToken(token, index, end);
  expect(token.isError(), isTrue);
  expect(token.toString(), message);
}

void expectRegExpBodyToken(Token token, int index, int end, String str) {
  expectToken(token, index, end);
  expect(token.isRegExpBody(), isTrue);
  expect(token.toString(), str);
}

void expectRegExpFlagsToken(Token token, int index, int end, String str) {
  expectToken(token, index, end);
  expect(token.isRegExpFlags(), isTrue);
  expect(token.toString(), str);
}

void main() {
  group('lexer', () {
    group('token', () {
      test('should tokenize a simple identifier', () {
        final tokens = lex('j');
        expect(tokens.length, 1);
        expectIdentifierToken(tokens[0], 0, 1, 'j');
      });

      test('should tokenize "this"', () {
        final tokens = lex('this');
        expect(tokens.length, 1);
        expectKeywordToken(tokens[0], 0, 4, 'this');
      });

      test('should tokenize a dotted identifier', () {
        final tokens = lex('j.k');
        expect(tokens.length, 3);
        expectIdentifierToken(tokens[0], 0, 1, 'j');
        expectCharacterToken(tokens[1], 1, 2, '.');
        expectIdentifierToken(tokens[2], 2, 3, 'k');
      });

      test('should tokenize a private identifier', () {
        final tokens = lex('#a');
        expect(tokens.length, 1);
        expectPrivateIdentifierToken(tokens[0], 0, 2, '#a');
      });

      test(
          'should throw an invalid character error when a hash character is discovered but '
          'not indicating a private identifier', () {
        expectErrorToken(
          lex('#')[0],
          0,
          1,
          'Lexer Error: Invalid character [#] at column 0 in expression [#]',
        );
        expectErrorToken(
          lex('#0')[0],
          0,
          1,
          'Lexer Error: Invalid character [#] at column 0 in expression [#0]',
        );
      });

      test('should tokenize a safe indexed operator', () {
        final tokens = lex('j?.[k]');
        expect(tokens.length, 5);
        expectOperatorToken(tokens[1], 1, 3, '?.');
        expectCharacterToken(tokens[2], 3, 4, '[');
        expectCharacterToken(tokens[4], 5, 6, ']');
      });

      test('should tokenize numbers', () {
        final tokens = lex('88');
        expect(tokens.length, 1);
        expectNumberToken(tokens[0], 0, 2, 88);
        // Dart port: integral literals without `.`/exponent are ints.
        expect(tokens[0].numValue, isA<int>());
      });

      test('should tokenize quoted strings with escaped quotes', () {
        expectStringToken(lex('"a\\""')[0], 0, 5, 'a"', StringTokenKind.Plain);
      });

      test('should tokenize a string', () {
        final tokens = lex('j-a.bc[22]+1.3|f:\'a\\\'c\':"d\\"e"');
        expectIdentifierToken(tokens[0], 0, 1, 'j');
        expectOperatorToken(tokens[1], 1, 2, '-');
        expectIdentifierToken(tokens[2], 2, 3, 'a');
        expectCharacterToken(tokens[3], 3, 4, '.');
        expectIdentifierToken(tokens[4], 4, 6, 'bc');
        expectCharacterToken(tokens[5], 6, 7, '[');
        expectNumberToken(tokens[6], 7, 9, 22);
        expectCharacterToken(tokens[7], 9, 10, ']');
        expectOperatorToken(tokens[8], 10, 11, '+');
        expectNumberToken(tokens[9], 11, 14, 1.3);
        expectOperatorToken(tokens[10], 14, 15, '|');
        expectIdentifierToken(tokens[11], 15, 16, 'f');
        expectCharacterToken(tokens[12], 16, 17, ':');
        expectStringToken(tokens[13], 17, 23, "a'c", StringTokenKind.Plain);
        expectCharacterToken(tokens[14], 23, 24, ':');
        expectStringToken(tokens[15], 24, 30, 'd"e', StringTokenKind.Plain);
      });

      test('should tokenize keywords', () {
        expect(lex('undefined')[0].isKeywordUndefined(), isTrue);
        expect(lex('typeof')[0].isKeywordTypeof(), isTrue);
        expect(lex('void')[0].isKeywordVoid(), isTrue);
        expect(lex('in')[0].isKeywordIn(), isTrue);
        expectKeywordToken(lex('instanceof')[0], 0, 10, 'instanceof');
        expect(lex('instanceof')[0].isKeywordInstanceOf(), isTrue);
      });

      test('should ignore whitespace', () {
        final tokens = lex('a \t \n \r b');
        expectIdentifierToken(tokens[0], 0, 1, 'a');
        expectIdentifierToken(tokens[1], 8, 9, 'b');
      });

      test('should tokenize escaped quoted string', () {
        const str = '"\\"\\n\\f\\r\\t\\v\\u00A0"';
        final tokens = lex(str);
        expect(tokens.length, 1);
        expect(tokens[0].toString(), '"\n\f\r\t\v\u00A0');
      });

      test('should tokenize relation', () {
        final tokens = lex('! == != < > <= >= === !==');
        expectOperatorToken(tokens[0], 0, 1, '!');
        expectOperatorToken(tokens[1], 2, 4, '==');
        expectOperatorToken(tokens[2], 5, 7, '!=');
        expectOperatorToken(tokens[3], 8, 9, '<');
        expectOperatorToken(tokens[4], 10, 11, '>');
        expectOperatorToken(tokens[5], 12, 14, '<=');
        expectOperatorToken(tokens[6], 15, 17, '>=');
        expectOperatorToken(tokens[7], 18, 21, '===');
        expectOperatorToken(tokens[8], 22, 25, '!==');
      });

      test('should tokenize method invocation', () {
        final tokens = lex('a.b.c (d) - e.f()');
        expectIdentifierToken(tokens[0], 0, 1, 'a');
        expectCharacterToken(tokens[1], 1, 2, '.');
        expectIdentifierToken(tokens[2], 2, 3, 'b');
        expectCharacterToken(tokens[3], 3, 4, '.');
        expectIdentifierToken(tokens[4], 4, 5, 'c');
        expectCharacterToken(tokens[5], 6, 7, '(');
        expectIdentifierToken(tokens[6], 7, 8, 'd');
        expectCharacterToken(tokens[7], 8, 9, ')');
        expectOperatorToken(tokens[8], 10, 11, '-');
        expectIdentifierToken(tokens[9], 12, 13, 'e');
        expectCharacterToken(tokens[10], 13, 14, '.');
        expectIdentifierToken(tokens[11], 14, 15, 'f');
        expectCharacterToken(tokens[12], 15, 16, '(');
        expectCharacterToken(tokens[13], 16, 17, ')');
      });

      test('should tokenize a safe method invocations', () {
        final tokens = lex('a.method?.()');
        expectIdentifierToken(tokens[0], 0, 1, 'a');
        expectCharacterToken(tokens[1], 1, 2, '.');
        expectIdentifierToken(tokens[2], 2, 8, 'method');
        expectOperatorToken(tokens[3], 8, 10, '?.');
        expectCharacterToken(tokens[4], 10, 11, '(');
        expectCharacterToken(tokens[5], 11, 12, ')');
      });

      test('should tokenize multiplication and exponentiation', () {
        final tokens = lex('1 * 2 ** 3');
        expectNumberToken(tokens[0], 0, 1, 1);
        expectOperatorToken(tokens[1], 2, 3, '*');
        expectNumberToken(tokens[2], 4, 5, 2);
        expectOperatorToken(tokens[3], 6, 8, '**');
        expectNumberToken(tokens[4], 9, 10, 3);
      });

      test('should tokenize number with exponent', () {
        var tokens = lex('0.5E-10');
        expect(tokens.length, 1);
        expectNumberToken(tokens[0], 0, 7, 0.5e-10);
        tokens = lex('0.5E+10');
        expectNumberToken(tokens[0], 0, 7, 0.5e10);
        // Dart port: non-simple literals are doubles.
        expect(tokens[0].numValue, isA<double>());
      });

      test('should return exception for invalid exponent', () {
        expectErrorToken(
          lex('0.5E-')[0],
          4,
          5,
          'Lexer Error: Invalid exponent at column 4 in expression [0.5E-]',
        );

        expectErrorToken(
          lex('0.5E-A')[0],
          4,
          5,
          'Lexer Error: Invalid exponent at column 4 in expression [0.5E-A]',
        );
      });

      test('should tokenize number starting with a dot', () {
        expectNumberToken(lex('.5')[0], 0, 2, 0.5);
      });

      test('should throw error on invalid unicode', () {
        expectErrorToken(
          lex("'\\u1''bla'")[0],
          2,
          2,
          "Lexer Error: Invalid unicode escape [\\u1''b] at column 2 in expression ['\\u1''bla']",
        );
      });

      test('should tokenize ?. and ?? as operators', () {
        expectOperatorToken(lex('?.')[0], 0, 2, '?.');
        expectOperatorToken(lex('??')[0], 0, 2, '??');
      });

      test('should tokenize number with separator', () {
        expectNumberToken(lex('123_456')[0], 0, 7, 123456);
        expectNumberToken(lex('1_000_000_000')[0], 0, 13, 1000000000);
        expectNumberToken(lex('123_456.78')[0], 0, 10, 123456.78);
        expectNumberToken(
            lex('123_456_789.123_456_789')[0], 0, 23, 123456789.123456789);
        expectNumberToken(lex('1_2_3_4')[0], 0, 7, 1234);
        expectNumberToken(lex('1_2_3_4.5_6_7_8')[0], 0, 15, 1234.5678);
      });

      test(
          'should tokenize number starting with an underscore as an identifier',
          () {
        expectIdentifierToken(lex('_123')[0], 0, 4, '_123');
        expectIdentifierToken(lex('_123_')[0], 0, 5, '_123_');
        expectIdentifierToken(lex('_1_2_3_')[0], 0, 7, '_1_2_3_');
      });

      test('should throw error for invalid number separators', () {
        expectErrorToken(
          lex('123_')[0],
          3,
          3,
          'Lexer Error: Invalid numeric separator at column 3 in expression [123_]',
        );
        expectErrorToken(
          lex('12__3')[0],
          2,
          2,
          'Lexer Error: Invalid numeric separator at column 2 in expression [12__3]',
        );
        expectErrorToken(
          lex('1_2_3_.456')[0],
          5,
          5,
          'Lexer Error: Invalid numeric separator at column 5 in expression [1_2_3_.456]',
        );
        expectErrorToken(
          lex('1_2_3._456')[0],
          6,
          6,
          'Lexer Error: Invalid numeric separator at column 6 in expression [1_2_3._456]',
        );
      });

      test('should tokenize assignment operators', () {
        expectOperatorToken(lex('=')[0], 0, 1, '=');
        expectOperatorToken(lex('+=')[0], 0, 2, '+=');
        expectOperatorToken(lex('-=')[0], 0, 2, '-=');
        expectOperatorToken(lex('*=')[0], 0, 2, '*=');
        expectOperatorToken(lex('a /= b')[1], 2, 4, '/=');
        expectOperatorToken(lex('%=')[0], 0, 2, '%=');
        expectOperatorToken(lex('**=')[0], 0, 3, '**=');
        expectOperatorToken(lex('&&=')[0], 0, 3, '&&=');
        expectOperatorToken(lex('||=')[0], 0, 3, '||=');
        expectOperatorToken(lex('??=')[0], 0, 3, '??=');
      });

      test(
          'should tokenize increment/decrement operators used together with plus/minus',
          () {
        final triplePlus = lex('+++a');
        expect(triplePlus.length, 3);
        expectOperatorToken(triplePlus[0], 0, 2, '++');
        expectOperatorToken(triplePlus[1], 2, 3, '+');
        expectIdentifierToken(triplePlus[2], 3, 4, 'a');

        final compoundAssignment = lex('a+++=b');
        expect(compoundAssignment.length, 4);
        expectIdentifierToken(compoundAssignment[0], 0, 1, 'a');
        expectOperatorToken(compoundAssignment[1], 1, 3, '++');
        expectOperatorToken(compoundAssignment[2], 3, 5, '+=');
        expectIdentifierToken(compoundAssignment[3], 5, 6, 'b');
      });

      test('should tokenize a spread operator', () {
        final tokens = lex('{...foo}');
        expect(tokens.length, 4);
        expectCharacterToken(tokens[0], 0, 1, '{');
        expectOperatorToken(tokens[1], 1, 4, '...');
        expectIdentifierToken(tokens[2], 4, 7, 'foo');
        expectCharacterToken(tokens[3], 7, 8, '}');
      });

      test('should produce an error for a spread with two dots', () {
        final tokens = lex('{..foo}');
        expect(tokens.length, 4);
        expectCharacterToken(tokens[0], 0, 1, '{');
        expectErrorToken(
          tokens[1],
          3,
          3,
          'Lexer Error: Unexpected character [.] at column 3 in expression [{..foo}]',
        );
        expectIdentifierToken(tokens[2], 3, 6, 'foo');
        expectCharacterToken(tokens[3], 6, 7, '}');
      });

      group('template literals', () {
        test('should tokenize template literal with no interpolations', () {
          final tokens = lex('`hello world`');
          expect(tokens.length, 1);
          expectStringToken(tokens[0], 0, 13, 'hello world',
              StringTokenKind.TemplateLiteralEnd);
        });

        test(
            'should tokenize template literal with an interpolation in the end',
            () {
          final tokens = lex(r'`hello ${name}`');
          expect(tokens.length, 5);
          expectStringToken(
              tokens[0], 0, 7, 'hello ', StringTokenKind.TemplateLiteralPart);
          expectOperatorToken(tokens[1], 7, 9, r'${');
          expectIdentifierToken(tokens[2], 9, 13, 'name');
          expectCharacterToken(tokens[3], 13, 14, '}');
          expectStringToken(
              tokens[4], 14, 15, '', StringTokenKind.TemplateLiteralEnd);
        });

        test(
            'should be able to use interpolation characters inside template string',
            () {
          expectStringToken(lex(r'`foo $`')[0], 0, 7, r'foo $',
              StringTokenKind.TemplateLiteralEnd);
          expectStringToken(lex('`foo }`')[0], 0, 7, 'foo }',
              StringTokenKind.TemplateLiteralEnd);
          expectStringToken(
            lex(r'`foo $ {}`')[0],
            0,
            10,
            r'foo $ {}',
            StringTokenKind.TemplateLiteralEnd,
          );
          expectStringToken(
            lex(r'`foo \${bar}`')[0],
            0,
            13,
            r'foo ${bar}',
            StringTokenKind.TemplateLiteralEnd,
          );
        });

        test(
            'should tokenize template literal with template literals inside the interpolation',
            () {
          final tokens = lex(r'`foo ${`hello ${`${a} - b`}`} baz`');
          expect(tokens.length, 13);
          expectStringToken(
              tokens[0], 0, 5, 'foo ', StringTokenKind.TemplateLiteralPart);
          expectOperatorToken(tokens[1], 5, 7, r'${');
          expectStringToken(
              tokens[2], 7, 14, 'hello ', StringTokenKind.TemplateLiteralPart);
          expectOperatorToken(tokens[3], 14, 16, r'${');
          expectStringToken(
              tokens[4], 16, 17, '', StringTokenKind.TemplateLiteralPart);
          expectOperatorToken(tokens[5], 17, 19, r'${');
          expectIdentifierToken(tokens[6], 19, 20, 'a');
          expectCharacterToken(tokens[7], 20, 21, '}');
          expectStringToken(
              tokens[8], 21, 26, ' - b', StringTokenKind.TemplateLiteralEnd);
          expectCharacterToken(tokens[9], 26, 27, '}');
          expectStringToken(
              tokens[10], 27, 28, '', StringTokenKind.TemplateLiteralEnd);
          expectCharacterToken(tokens[11], 28, 29, '}');
          expectStringToken(
              tokens[12], 29, 34, ' baz', StringTokenKind.TemplateLiteralEnd);
        });

        test(
            'should tokenize template literal with an object literal inside the interpolation',
            () {
          final tokens = lex(r'`foo ${{$: true}} baz`');
          expect(tokens.length, 9);
          expectStringToken(
              tokens[0], 0, 5, 'foo ', StringTokenKind.TemplateLiteralPart);
          expectOperatorToken(tokens[1], 5, 7, r'${');
          expectCharacterToken(tokens[2], 7, 8, '{');
          expectIdentifierToken(tokens[3], 8, 9, r'$');
          expectCharacterToken(tokens[4], 9, 10, ':');
          expectKeywordToken(tokens[5], 11, 15, 'true');
          expectCharacterToken(tokens[6], 15, 16, '}');
          expectCharacterToken(tokens[7], 16, 17, '}');
          expectStringToken(
              tokens[8], 17, 22, ' baz', StringTokenKind.TemplateLiteralEnd);
        });

        test(
            'should produce an error for an unterminated template literal with an interpolation',
            () {
          final tokens = lex(r'`hello ${name}!');
          expect(tokens.length, 5);
          expectStringToken(
              tokens[0], 0, 7, 'hello ', StringTokenKind.TemplateLiteralPart);
          expectOperatorToken(tokens[1], 7, 9, r'${');
          expectIdentifierToken(tokens[2], 9, 13, 'name');
          expectCharacterToken(tokens[3], 13, 14, '}');
          expectErrorToken(
            tokens[4],
            15,
            15,
            r'Lexer Error: Unterminated template literal at column 15 in expression [`hello ${name}!]',
          );
        });

        test('should tokenize nested tagged template literals', () {
          final tokens = lex(r'tag`hello ${tag`world`}`');
          expect(tokens.length, 7);
          expectIdentifierToken(tokens[0], 0, 3, 'tag');
          expectStringToken(
              tokens[1], 3, 10, 'hello ', StringTokenKind.TemplateLiteralPart);
          expectOperatorToken(tokens[2], 10, 12, r'${');
          expectIdentifierToken(tokens[3], 12, 15, 'tag');
          expectStringToken(
              tokens[4], 15, 22, 'world', StringTokenKind.TemplateLiteralEnd);
          expectCharacterToken(tokens[5], 22, 23, '}');
          expectStringToken(
              tokens[6], 23, 24, '', StringTokenKind.TemplateLiteralEnd);
        });
      });

      group('regular expressions', () {
        test('should tokenize a regex with flags', () {
          final tokens = lex('/abc/gim');
          expect(tokens.length, 2);
          expectRegExpBodyToken(tokens[0], 0, 5, 'abc');
          expectRegExpFlagsToken(tokens[1], 5, 8, 'gim');
        });

        test(
            'should tokenize a regex with un-escaped slashes in a character class',
            () {
          final tokens = lex('/[a/]\$/');
          expect(tokens.length, 1);
          expectRegExpBodyToken(tokens[0], 0, 7, '[a/]\$');
        });

        test('should tokenize a regex after several negation operators', () {
          final tokens = lex('log(!!!!!!/a/.test("1"))');
          expect(tokens.length, 15);
          expectRegExpBodyToken(tokens[8], 10, 13, 'a');
          expectCharacterToken(tokens[9], 13, 14, '.');
        });

        test(
            'should not tokenize a regex preceded by a non-null assertion on an identifier',
            () {
          final tokens = lex('foo! / 2');
          expect(tokens.length, 4);
          expectIdentifierToken(tokens[0], 0, 3, 'foo');
          expectOperatorToken(tokens[1], 3, 4, '!');
          expectOperatorToken(tokens[2], 5, 6, '/');
          expectNumberToken(tokens[3], 7, 8, 2);
        });

        test('should not tokenize consecutive regexes', () {
          final tokens = lex('/ 1 / 2 / 3 / 4');
          expect(tokens.length, 6);
          expectRegExpBodyToken(tokens[0], 0, 5, ' 1 ');
          expectNumberToken(tokens[1], 6, 7, 2);
          expectOperatorToken(tokens[2], 8, 9, '/');
          expectNumberToken(tokens[3], 10, 11, 3);
          expectOperatorToken(tokens[4], 12, 13, '/');
          expectNumberToken(tokens[5], 14, 15, 4);
        });

        test('should not tokenize regex-like characters inside of a pipe', () {
          final tokens = lex("foo / 1000 | date: 'M/d/yy'");
          expect(tokens.length, 7);
          expectIdentifierToken(tokens[0], 0, 3, 'foo');
          expectOperatorToken(tokens[1], 4, 5, '/');
          expectNumberToken(tokens[2], 6, 10, 1000);
          expectOperatorToken(tokens[3], 11, 12, '|');
          expectIdentifierToken(tokens[4], 13, 17, 'date');
          expectCharacterToken(tokens[5], 17, 18, ':');
          expectStringToken(tokens[6], 19, 27, 'M/d/yy', StringTokenKind.Plain);
        });

        test('should produce an error for an unterminated regex', () {
          expectErrorToken(
            lex('/a')[0],
            2,
            2,
            'Lexer Error: Unterminated regular expression at column 2 in expression [/a]',
          );
        });

        test('should tokenize an arrow function with parenthesis', () {
          final tokens = lex('(a, b) => a + b');
          expect(tokens.length, 9);
          expectCharacterToken(tokens[0], 0, 1, '(');
          expectIdentifierToken(tokens[1], 1, 2, 'a');
          expectCharacterToken(tokens[2], 2, 3, ',');
          expectIdentifierToken(tokens[3], 4, 5, 'b');
          expectCharacterToken(tokens[4], 5, 6, ')');
          expectOperatorToken(tokens[5], 7, 9, '=>');
          expectIdentifierToken(tokens[6], 10, 11, 'a');
          expectOperatorToken(tokens[7], 12, 13, '+');
          expectIdentifierToken(tokens[8], 14, 15, 'b');
        });
      });
    });
  });
}
