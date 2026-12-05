import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';
import 'package:test/test.dart';

List<String> lexemes(String src) =>
    tokenize(src).toList().map((t) => t.lexeme).toList()..removeLast();

List<String> kinds(String src) =>
    tokenize(src).toList().map((t) => t.kindName).toList()..removeLast();

void main() {
  group('lexer', () {
    test('identifiers including \$ and keywords', () {
      expect(lexemes(r'class $foo _bar a$b1 await'),
          ['class', r'$foo', '_bar', r'a$b1', 'await']);
      expect(kinds('class x').toSet(), {'identifier'});
    });

    test('all multi-char operators', () {
      expect(lexemes('a >>> b >>>= c ??= d ...? e ?. f => g ?.. h ~/= i'), [
        'a',
        '>>>',
        'b',
        '>>>=',
        'c',
        '??=',
        'd',
        '...?',
        'e',
        '?.',
        'f',
        '=>',
        'g',
        '?..',
        'h',
        '~/=',
        'i'
      ]);
      expect(lexemes('x<<=1; y>>=2; z>=3; w==4; v!=5; u&&t||s; ++r; q--'), [
        'x',
        '<<=',
        '1',
        ';',
        'y',
        '>>=',
        '2',
        ';',
        'z',
        '>=',
        '3',
        ';',
        'w',
        '==',
        '4',
        ';',
        'v',
        '!=',
        '5',
        ';',
        'u',
        '&&',
        't',
        '||',
        's',
        ';',
        '++',
        'r',
        ';',
        'q',
        '--'
      ]);
      expect(lexemes('... .. . ?? ? : @ #sym'),
          ['...', '..', '.', '??', '?', ':', '@', '#', 'sym']);
    });

    test('generic closers are single tokens with gt kinds', () {
      final ts = tokenize('Map<String, List<int>> m;');
      final gg = ts.toList().firstWhere((t) => t.lexeme == '>>');
      expect(gg.kind, TokenKind.gtGt);
      expect(TokenKind.gtCount(TokenKind.gtGtGt), 3);
    });

    test('numbers: hex, exponents, separators, leading dot', () {
      expect(lexemes('0xFF 0XAB_CD 1_000_000 1.5e10 2E-3 .5 3.toString()'), [
        '0xFF',
        '0XAB_CD',
        '1_000_000',
        '1.5e10',
        '2E-3',
        '.5',
        '3',
        '.',
        'toString',
        '(',
        ')'
      ]);
      expect(kinds('1.5e+3'), ['number']);
    });

    test('single, double, raw and triple-quoted strings', () {
      const tq = "'''";
      const dq3 = '"""';
      const src = 'a \'x\' "y" r\'\\n\$x\' r${dq3}raw$dq3 $tq\nx\n$tq';
      expect(lexemes(src), [
        'a',
        "'x'",
        '"y"',
        r"r'\n$x'",
        'r${dq3}raw$dq3',
        '$tq\nx\n$tq',
      ]);
      expect(kinds(r"'a' 'b' r'c'"), ['string', 'string', 'string']);
    });

    test('nested interpolation with braces and inner strings', () {
      const src =
          r'''x = 'a ${b + "c${d}" + {'k': 1}['k'].toString()} e $f';''';
      final toks = lexemes(src);
      expect(toks, ['x', '=', src.substring(4, src.length - 1), ';']);
    });

    test('interpolation containing comments and closing-brace strings', () {
      const src = r'''s = "${ /* } */ m['}'] // }
      } tail";''';
      expect(kinds(src), ['identifier', '=', 'string', ';']);
    });

    test('escaped quotes and dollars do not end strings', () {
      expect(lexemes(r"'it\'s \$x' x"), [r"'it\'s \$x'", 'x']);
    });

    test('nested block comments and line comments are skipped', () {
      expect(lexemes('a /* x /* y */ z */ b // c\n d'), ['a', 'b', 'd']);
    });

    test('doc comments are available before a token', () {
      final ts = tokenize('/// Hello\n/// World\n// plain\nclass A {}\n'
          '/** Block */ class B {}');
      expect(ts.docCommentBefore(0), isNull); // plain comment intervenes
      final b = ts.toList().indexWhere((t) => t.lexeme == 'B') - 1;
      expect(ts.docCommentBefore(b), '/** Block */');
      final ts2 = tokenize('/// Hello\n/// World\nclass A {}');
      expect(ts2.docCommentBefore(0), '/// Hello\n/// World');
    });

    test('script tag and BOM are skipped', () {
      expect(lexemes('#!/usr/bin/env dart\nmain() {}'),
          ['main', '(', ')', '{', '}']);
      expect(lexemes('﻿library;'), ['library', ';']);
    });

    test('brackets are matched', () {
      final ts = tokenize('f(a, [b, {c}]) { g(); }');
      final l = ts.toList();
      final open = l.lastIndexWhere((t) => t.lexeme == '{');
      final close = l.lastIndexWhere((t) => t.lexeme == '}');
      expect(ts.matches[open], close);
      expect(ts.matches[close], open);
      expect(ts.matches[1], l.indexWhere((t) => t.lexeme == ')'));
    });

    test('unterminated string and comment are reported, not thrown', () {
      final ts = tokenize("var s = 'abc\nvar t = 1; /* open");
      expect(
          ts.errors.map((e) => e.message),
          containsAll(
              ['Unterminated string literal', 'Unterminated block comment']));
      expect(ts.kinds[ts.eofIndex], TokenKind.eof);
    });

    test('unmatched brackets reported', () {
      final ts = tokenize('class A { void f() { }');
      expect(ts.errors, isNotEmpty);
      final ts2 = tokenize('a ) b');
      expect(ts2.errors.single.message, contains('Unmatched'));
    });

    test('unexpected characters become error tokens', () {
      final ts = tokenize('a ¤ b');
      expect(ts.toList().map((t) => t.kindName), contains('error'));
      expect(ts.errors, hasLength(1));
    });

    test('adjacent string literals are separate tokens', () {
      expect(kinds("'a' \"b\" '''c'''"), ['string', 'string', 'string']);
    });

    test('raw string identifier r alone is an identifier', () {
      expect(kinds("r + r'x'"), ['identifier', 'operator', 'string']);
    });
  });
}
