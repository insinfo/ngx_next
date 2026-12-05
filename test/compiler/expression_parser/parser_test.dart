// Ported from angular/packages/compiler/test/expression_parser/parser_spec.ts

import 'package:ngx_next/src/compiler/expression_parser/ast.dart';
import 'package:ngx_next/src/compiler/expression_parser/lexer.dart';
import 'package:ngx_next/src/compiler/expression_parser/parser.dart';
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:test/test.dart';

import 'utils/span.dart';
import 'utils/unparser.dart';
import 'utils/validator.dart';

void main() {
  group('parser', () {
    group('parseAction', () {
      test('should parse numbers', () {
        checkAction('1');
        expect((parseAction('1').ast as LiteralPrimitive).value, isA<int>());
        expect((parseAction('1.5').ast as LiteralPrimitive).value, 1.5);
      });

      test('should parse strings', () {
        checkAction("'1'", '"1"');
        checkAction('"1"');
      });

      test('should parse null and undefined', () {
        checkAction('null');
        checkAction('undefined');
        expect((parseAction('null').ast as LiteralPrimitive).value, isNull);
        expect((parseAction('undefined').ast as LiteralPrimitive).value,
            same(undefined));
      });

      test('should parse unary - and + expressions', () {
        checkAction('-1', '-1');
        checkAction('+1', '+1');
        checkAction("-'1'", '-"1"');
        checkAction("+'1'", '+"1"');
      });

      test('should parse unary ! expressions', () {
        checkAction('!true');
        checkAction('!!true');
        checkAction('!!!true');
      });

      test('should parse postfix ! expression', () {
        checkAction('true!');
        checkAction('a!.b');
        checkAction('a!!!!.b');
        checkAction('a!()');
        checkAction('a.b!()');
      });

      test('should parse exponentiation expressions', () {
        checkAction('1*2**3', '1 * 2 ** 3');
      });

      test('should allow ++ and -- on the left-hand side of **', () {
        checkAction('a++ ** 2');
        checkAction('++a ** 2');
        checkAction('a.b++ ** 2');
        checkAction('a ** b++ ** c');
      });

      test('should not allow other unary operators on the left-hand side of **',
          () {
        const error =
            'Unary operator used immediately before exponentiation expression';
        expectActionError('-a ** 2', error);
        expectActionError('+a ** 2', error);
        expectActionError('!a ** 2', error);
        expectActionError('typeof a ** 2', error);
        expectActionError('void a ** 2', error);
      });

      test('should parse multiplicative and additive expressions', () {
        checkAction('3*4/2%5', '3 * 4 / 2 % 5');
        checkAction('3 + 6 - 2');
      });

      test('should parse relational expressions', () {
        checkAction('2 < 3');
        checkAction('2 > 3');
        checkAction('2 <= 2');
        checkAction('2 >= 2');
        checkAction('"key" in obj');
        checkAction('foo instanceof Foo');
      });

      test('should parse (strict) equality expressions', () {
        checkAction('2 == 3');
        checkAction('2 != 3');
        checkAction('2 === 3');
        checkAction('2 !== 3');
      });

      test('should parse logical expressions', () {
        checkAction('true && true');
        checkAction('true || false');
        checkAction('null ?? 0');
        checkAction('null ?? undefined ?? 0');
      });

      test('should respect operator precedence', () {
        final ast = parseAction('1 + 2 * 3').ast as Binary;
        expect(ast.operation, '+');
        expect((ast.right as Binary).operation, '*');

        final or = parseAction('a || b && c').ast as Binary;
        expect(or.operation, '||');
        expect((or.right as Binary).operation, '&&');

        final cmp = parseAction('a + 1 < b == c').ast as Binary;
        expect(cmp.operation, '==');
        expect((cmp.left as Binary).operation, '<');
        expect(((cmp.left as Binary).left as Binary).operation, '+');

        // `**` is right-associative.
        final pow = parseAction('2 ** 3 ** 2').ast as Binary;
        expect(pow.left, isA<LiteralPrimitive>());
        expect((pow.right as Binary).operation, '**');
      });

      test('should parse typeof and void expressions', () {
        checkAction('typeof {} === "object"');
        checkAction('(!(typeof {} === "number"))');
        checkAction('void 0');
        checkAction('(!(void 0))');
      });

      test('should parse grouped expressions', () {
        checkAction('(1 + 2) * 3');
      });

      test('should throw on invalid in expressions', () {
        expectActionError('in', 'Unexpected token in');
        expectActionError('in foo', 'Unexpected token in');
        expectActionError(
          "'foo' in",
          "Unexpected end of expression: 'foo' in at the end of the expression ['foo' in]",
        );
      });

      test('should ignore comments in expressions', () {
        checkAction('a //comment', 'a');
      });

      test('should retain // in string literals', () {
        checkAction('"http://www.google.com"', '"http://www.google.com"');
      });

      test('should parse an empty string', () {
        checkAction('');
        expect(parseAction('').ast, isA<EmptyExpr>());
      });

      test('should parse assignment operators with property reads', () {
        for (final op in [
          '=',
          '+=',
          '-=',
          '*=',
          '/=',
          '%=',
          '**=',
          '&&=',
          '||=',
          '??='
        ]) {
          checkAction('a $op b');
        }
      });

      test('should parse assignment operators with keyed reads', () {
        for (final op in [
          '=',
          '+=',
          '-=',
          '*=',
          '/=',
          '%=',
          '**=',
          '&&=',
          '||=',
          '??='
        ]) {
          checkAction('a[0] $op b');
        }
      });

      test('should parse prefix ++ and --', () {
        checkAction('++a');
        checkAction('--a');
        checkAction('++a.b');
        checkAction('--a[0]');
        checkAction('++this.a', '++a');
        checkAction('++a!');
        checkAction('++(a)');
      });

      test('should parse postfix ++ and --', () {
        checkAction('a++');
        checkAction('a--');
        checkAction('a.b++');
        checkAction('a[0]--');
        checkAction('this.a++', 'a++');
        checkAction('a!++');
        checkAction('(a)--');
        final ast = parseAction('a++').ast as Unary;
        expect(ast.isPrefix, isFalse);
        expect(ast.operator, '++');
      });

      test('should parse consecutive unary expressions', () {
        checkAction('- - foo++', '- -foo++');
        checkAction('+ + foo++', '+ +foo++');
        checkAction('- ++foo', '-++foo');
        checkAction('a+++b', 'a++ + b');
        checkAction('a---b', 'a-- - b');
        checkAction('a+++b+++c', 'a++ + b++ + c');
        checkAction('a - -b');
        checkAction('a + + b', 'a + +b');
      });

      test('should allow ++ and -- expressions as operands of other operators',
          () {
        checkAction('a++ instanceof b');
        checkAction('a ? b++ : c--');
        checkAction('o[a++]');
        checkAction('f(a++)');
        checkAction('{x: a++}');
        checkAction('c += a++');
        checkAction('a.b[c++].d++');
      });

      group('literals', () {
        test('should parse array', () {
          checkAction('[1][0]');
          checkAction('[[1]][0][0]');
          checkAction('[]');
          checkAction('[].length');
          checkAction('[1, 2].length');
          checkAction('[1, 2,]', '[1, 2]');
        });

        test('should parse map', () {
          checkAction('{}');
          checkAction('{a: 1, "b": 2}[2]');
          checkAction('{}["a"]');
          checkAction('{a: 1, b: 2,}', '{a: 1, b: 2}');
        });

        test('should only allow identifier, string, or keyword as map key', () {
          expectActionError('{(:0}', 'expected identifier, keyword, or string');
          expectActionError(
              '{1234:0}', 'expected identifier, keyword, or string');
          expectActionError(
              '{#myField:0}', 'expected identifier, keyword or string');
        });

        test('should parse property shorthand declarations', () {
          checkAction('{a, b, c}', '{a: a, b: b, c: c}');
          checkAction('{a: 1, b}', '{a: 1, b: b}');
          checkAction('{a, b: 1}', '{a: a, b: 1}');
        });

        test(
            'should not allow property shorthand declaration on quoted properties',
            () {
          expectActionError('{"a-b"}', 'expected : at column 7');
        });

        test(
            'should not infer invalid identifiers as shorthand property declarations',
            () {
          expectActionError('{a.b}', 'expected } at column 3');
          expectActionError('{a["b"]}', 'expected } at column 3');
          expectActionError(
              '{1234}', ' expected identifier, keyword, or string at column 2');
        });

        test('should parse spread assignments in object literals', () {
          checkAction('{...foo}');
          checkAction('{one: 1, ...foo, two: 2}');
          checkAction('{...{...{...{foo: 1}}}}');
        });

        test('should spread elements in array literals', () {
          checkAction('[...foo]');
          checkAction('[1, ...foo, 2]');
          checkAction('[a, ...b, ...[1, 2, 3]]');
        });
      });

      group('member access', () {
        test('should parse field access', () {
          checkAction('a');
          checkAction('this.a', 'a');
          checkAction('a.a');
          expect((parseAction('this.a').ast as PropertyRead).receiver,
              isA<ThisReceiver>());
        });

        test('should error for private identifiers with implicit receiver', () {
          checkActionWithError(
            '#privateField',
            '',
            'Private identifiers are not supported. Unexpected private identifier: #privateField at column 1',
          );
        });

        test('should only allow identifier or keyword as member names', () {
          checkActionWithError('x.', 'x.', 'identifier or keyword');
          checkActionWithError('x.(', 'x.', 'identifier or keyword');
          checkActionWithError('x. 1234', 'x.', 'identifier or keyword');
          checkActionWithError('x."foo"', 'x.', 'identifier or keyword');
          checkActionWithError(
            'x.#privateField',
            'x.',
            'Private identifiers are not supported. Unexpected private identifier: #privateField, expected identifier or keyword',
          );
        });

        test('should parse safe field access', () {
          checkAction('a?.a');
          checkAction('a.a?.a');
          expect(parseAction('a?.b').ast, isA<SafePropertyRead>());
        });

        test('should parse incomplete safe field accesses', () {
          checkActionWithError('a?.a.', 'a?.a.', 'identifier or keyword');
          checkActionWithError('a.a?.a.', 'a.a?.a.', 'identifier or keyword');
          checkActionWithError(
              'a.a?.a?. 1234', 'a.a?.a?.', 'identifier or keyword');
        });
      });

      group('property write', () {
        test('should parse property writes', () {
          checkAction('a.a = 1 + 2');
          checkAction('this.a.a = 1 + 2', 'a.a = 1 + 2');
          checkAction('a.a.a = 1 + 2');
        });

        test('should recover on empty and incomplete rvalues', () {
          checkActionWithError(
              'a.a = ', 'a.a = ', 'Unexpected end of expression');
          checkActionWithError(
              'a.a = 1 + ', 'a.a = 1 + ', 'Unexpected end of expression');
        });

        test('should recover on missing properties', () {
          checkActionWithError(
            'a. = 1',
            'a. = 1',
            'Expected identifier for property access at column 2',
          );
        });

        test('should error on writes after a property write', () {
          final ast = parseAction('a.a = 1 = 2');
          expect(unparse(ast), 'a.a = 1');
          validate(ast);

          expect(ast.errors.length, 1);
          expect(ast.errors[0].msg, contains("Unexpected token '='"));
        });
      });

      group('calls', () {
        test('should parse calls', () {
          checkAction('fn()');
          checkAction('add(1, 2)');
          checkAction('a.add(1, 2)');
          checkAction('fn().add(1, 2)');
          checkAction('fn()(1, 2)');
        });

        test(
            'should parse an EmptyExpr with a correct span for a trailing empty argument',
            () {
          final ast = parseAction('fn(1, )').ast as Call;
          expect(ast.args[1], isA<EmptyExpr>());
          final sourceSpan = ast.args[1].sourceSpan;
          expect([sourceSpan.start, sourceSpan.end], [5, 6]);
        });

        test('should parse safe calls', () {
          checkAction('fn?.()');
          checkAction('add?.(1, 2)');
          checkAction('a?.add?.(1, 2)');
          checkAction('fn?.()?.(1, 2)');
          expect(parseAction('fn?.()').ast, isA<SafeCall>());
        });

        test('should parse rest arguments in calls', () {
          checkAction('fn(...foo)');
          checkAction('fn(1, ...foo, 2)');
          checkAction('fn?.(a, ...b, ...[1, 2, 3])');
        });
      });

      group('keyed read', () {
        test('should parse keyed reads', () {
          checkBinding('a["a"]');
          checkBinding('this.a["a"]', 'a["a"]');
          checkBinding('a.a["a"]');
        });

        test('should parse safe keyed reads', () {
          checkBinding('a?.["a"]');
          checkBinding('this.a?.["a"]', 'a?.["a"]');
          checkBinding('a.a?.["a" | foo]', 'a.a?.[("a" | foo)]');
          expect(parseBinding('a?.[0]').ast, isA<SafeKeyedRead>());
        });

        test('should recover on malformed keyed reads', () {
          checkActionWithError('a[]', 'a[]', 'Key access cannot be empty');
          checkActionWithError('a[1 + ]', 'a[1 + ]', 'Unexpected token ]');
          checkActionWithError('a[1 + 2', 'a[1 + 2]',
              'Missing expected ] at the end of the expression');
          checkActionWithError('a[1 + ', 'a[1 + ]',
              'Missing expected ] at the end of the expression');
        });
      });

      group('keyed write', () {
        test('should parse keyed writes', () {
          checkAction('a["a"] = 1 + 2');
          checkAction('this.a["a"] = 1 + 2', 'a["a"] = 1 + 2');
          checkAction('a.a["a"] = 1 + 2');
        });

        test('should report on safe keyed writes', () {
          expectActionError(
              'a?.["a"] = 123', 'cannot be used in the assignment');
        });

        test('should recover on incomplete and unterminated keys', () {
          final ast = parseAction('a[1 + = 1');
          expect(unparse(ast), 'a[1 + ] = 1');
          validate(ast);

          final errors = ast.errors.map((e) => e.msg).toList();
          expect(errors.length, 2);
          expect(errors[0], contains('Unexpected token ='));
          expect(errors[1], contains('Missing expected ]'));
        });

        test('should recover on parenthesized empty rvalues', () {
          final ast = parseAction('(a[1] = b) = c = d');
          expect(unparse(ast), '(a[1] = b)');
          validate(ast);

          expect(ast.errors.length, 1);
          expect(ast.errors[0].msg, contains("Unexpected token '='"));
        });
      });

      group('conditional', () {
        test('should parse ternary/conditional expressions', () {
          checkAction('7 == 3 + 4 ? 10 : 20');
          checkAction('false ? 10 : 20');
          final ast = parseAction('a ? b : c ? d : e').ast as Conditional;
          expect(ast.falseExp, isA<Conditional>());
        });

        test('should report incorrect ternary operator syntax', () {
          expectActionError('true?1',
              'Conditional expression true?1 requires all 3 expressions');
        });
      });

      group('assignment', () {
        test('should support field assignments', () {
          checkAction('a = 12');
          checkAction('a.a.a = 123');
          checkAction('a = 123; b = 234;');
          expect(parseAction('a = 1; b = 2').ast, isA<Chain>());
        });

        test('should report on safe field assignments', () {
          expectActionError('a?.a = 123', 'cannot be used in the assignment');
        });

        test('should report invalid increment/decrement expressions', () {
          expectActionError('-- foo++', 'cannot be used in the assignment');
          expectActionError('a?.a++', 'cannot be used in the assignment');
          expectActionError('++a?.[0]', 'cannot be used in the assignment');
          expectActionError('5++', 'cannot be used in the assignment');
          expectActionError('foo()++', 'cannot be used in the assignment');
          expectActionError(
              '(foo + bar)++', 'cannot be used in the assignment');
          expectActionError('"foo"++', 'cannot be used in the assignment');
        });

        test('should report unexpected token for chained postfix operators',
            () {
          expectActionError('foo++ ++', "Unexpected token '++'");
          expectActionError('foo-- --', "Unexpected token '--'");
        });

        test('should not allow member access or calls after a postfix update',
            () {
          expectActionError('foo++.bar', "Unexpected token '.'");
          expectActionError('foo++[0]', "Unexpected token '['");
          expectActionError('foo++()', "Unexpected token '('");
        });
      });

      test('should error when using pipes', () {
        expectActionError('x|blah', 'Cannot have a pipe');
      });

      test('should report when encountering interpolation', () {
        expectActionError('{{a()}}',
            'Got interpolation ({{}}) where expression was expected');
      });

      test('should not report interpolation inside a string', () {
        expect(parseAction('"{{a()}}"').errors, isEmpty);
        expect(parseAction("'{{a()}}'").errors, isEmpty);
        expect(parseAction('"{{a(\'\\"\')}}"').errors, isEmpty);
      });

      group('template literals', () {
        test('should parse template literals without interpolations', () {
          checkBinding('`hello world`');
          checkBinding(r'`foo $`');
          checkBinding('`foo }`');
          checkBinding(r'`foo $ {}`');
        });

        test('should parse template literals with interpolations', () {
          checkBinding(r'`hello ${name}`');
          checkBinding(r'`${name} Johnson`');
          checkBinding(r'`foo${bar}baz`');
          checkBinding(r'`${a} - ${b} - ${c}`');
          checkBinding(r'`foo ${{$: true}} baz`');
          checkBinding(r'`foo ${`hello ${`${a} - b`}`} baz`');
          checkBinding(r'[`hello ${name}`, `see ${name} later`]');
          checkBinding(r'`hello ${name}` + 123');
          final ast = parseBinding(r'`a ${b} c ${d} e`').ast as TemplateLiteral;
          expect(ast.elements.map((e) => e.text).toList(), ['a ', ' c ', ' e']);
          expect(ast.expressions.length, 2);
        });

        test('should parse template literals with pipes inside interpolations',
            () {
          checkBinding(r'`hello ${name | capitalize}!!!`',
              r'`hello ${(name | capitalize)}!!!`');
        });

        test('should report error if interpolation is empty', () {
          checkBinding(r'`hello ${}`');
          expectBindingError(
              r'`hello ${}`', 'Template literal interpolation cannot be empty');
        });

        test('should not report errors for valid interpolations', () {
          for (final text in [
            r'`${a}`',
            r'`${a + b}`',
            r'`${condition ? a : b}`',
            r'`${a?.b}`',
            r'`${fn(a, [b, c])}`',
            r'`${{a: 1}.a}`',
            r'`${() => a}`',
            r'`${a | pipe: b}`',
            r'`outer ${`inner ${a}`}`',
            r'tag`${a}`',
          ]) {
            expect(parseBinding(text).errors, isEmpty, reason: text);
          }
        });

        test(
            'should report an error if an interpolation has unexpected tokens after the expression',
            () {
          expectBindingError(r'`hello ${a b} world`', 'Missing expected }');
          expectBindingError(r'`hello ${a & b} world`', 'Missing expected }');
          expectBindingError(
              r'`hello ${`nested ${a b}`} world`', 'Missing expected }');
          expectBindingError(r'tag`hello ${a b} world`', 'Missing expected }');
          expectActionError(r'`hello ${a; b} world`', 'Missing expected }');
        });

        test('should report an error if an interpolation is not closed', () {
          expectBindingError(
              r'`hello ${a', 'Missing expected } at the end of the expression');
        });

        test(
            'should report an error if a template literal with an interpolation is not closed',
            () {
          expectBindingError(
              r'`hello ${a}', 'Unterminated template literal', 1);
          expectBindingError(r'`hello ${a} and ${b} world',
              'Unterminated template literal', 1);
        });

        test(
            'should retain all the elements and expressions of a malformed template literal',
            () {
          for (final text in [
            r'`before ${a b} after`',
            r'`before ${a b} ${c d} after`',
            r'`before ${a & b} after`',
            r'`before ${a; b} after`',
          ]) {
            final result = validate(parseAction(text));
            final literal = result.ast as TemplateLiteral;
            expect(result.errors, isNotEmpty, reason: text);
            expect(literal.elements.length, literal.expressions.length + 1,
                reason: text);
          }
        });

        test('should parse tagged template literals', () {
          checkBinding('tag`hello!`');
          checkBinding('tags.first`hello!`');
          checkBinding('tags[0]`hello!`');
          checkBinding('(tag ?? otherTag)`hello!`');
          checkBinding(r'tag`hello ${name}!`');
          checkBinding(r'tag!`hello ${name}!`');
          expect(parseBinding('tag`x`').ast, isA<TaggedTemplateLiteral>());
        });

        test('should not mistake operator for tagged literal tag', () {
          checkBinding('typeof `hello!`');
          checkBinding(r'typeof `hello ${name}!`');
        });
      });

      group('regular expression literals', () {
        test('should parse regular expression literals', () {
          checkBinding('/abc/');
          checkBinding(r'/[a/]$/gi');
          checkBinding(r'/a\w+/gim');
          checkBinding(r'/^http:\/\/foo\.bar/i');
          final ast = parseBinding('/abc/g').ast as RegularExpressionLiteral;
          expect(ast.body, 'abc');
          expect(ast.flags, 'g');
        });

        test(
            'should parse a regular expression that is a part of other expressions',
            () {
          checkBinding('/abc/.test("foo")');
          checkBinding('"foo".match(/(abc)/)[1].toUpperCase()');
          checkBinding('/abc/.test("foo") && something || somethingElse');
          checkBinding(
              r'url.replace(/^\//, "") //comment', r'url.replace(/^\//, "")');
        });

        test('should report invalid and duplicated regular expression flags',
            () {
          expectBindingError(
              '"foo".match(/abc/O)', 'Unsupported regular expression flag "O"');
          expectBindingError(
              '"foo".match(/abc/gig)', 'Duplicate regular expression flag "g"');
        });
      });
    });

    group('parse spans', () {
      test('should record property read span', () {
        final ast = parseAction('foo');
        expect(unparseWithSpan(ast), contains(('foo', 'foo')));
        expect(unparseWithSpan(ast), contains(('foo', '[nameSpan] foo')));
      });

      test('should record accessed and safe property read span', () {
        expect(unparseWithSpan(parseAction('foo.bar')),
            contains(('foo.bar', 'foo.bar')));
        expect(unparseWithSpan(parseAction('foo.bar')),
            contains(('foo.bar', '[nameSpan] bar')));
        expect(unparseWithSpan(parseAction('foo?.bar')),
            contains(('foo?.bar', '[nameSpan] bar')));
      });

      test('should record call and argument spans', () {
        final ast = parseAction('foo()');
        expect(unparseWithSpan(ast), contains(('foo()', 'foo()')));
        expect(unparseWithSpan(ast), contains(('foo()', '[argumentSpan] ')));
        expect(unparseWithSpan(ast), contains(('foo', '[nameSpan] foo')));
        expect(
          unparseWithSpan(parseAction('foo(1 + 2)')),
          contains(('foo(1 + 2)', '[argumentSpan] 1 + 2')),
        );
      });

      test('should record property write span', () {
        final ast = parseAction('a.b = c');
        expect(unparseWithSpan(ast), contains(('a.b = c', 'a.b = c')));
        expect(unparseWithSpan(ast), contains(('a.b', '[nameSpan] b')));
      });

      test(
          'should record spans for untagged template literals with interpolations',
          () {
        final ast = parseAction(r'`before ${one} - ${two} - ${three} after`');
        expect(unparseWithSpan(ast), [
          (
            r'`before ${one} - ${two} - ${three} after`',
            r'`before ${one} - ${two} - ${three} after`'
          ),
          ('before ', '`before '),
          ('one', 'one'),
          ('one', '[nameSpan] one'),
          ('', ''), // Implicit receiver
          (' - ', ' - '),
          ('two', 'two'),
          ('two', '[nameSpan] two'),
          ('', ''), // Implicit receiver
          (' - ', ' - '),
          ('three', 'three'),
          ('three', '[nameSpan] three'),
          ('', ''), // Implicit receiver
          (' after', ' after`'),
        ]);
      });

      test(
          'should record spans for tagged template literal with no interpolations',
          () {
        expect(unparseWithSpan(parseAction('tag`text`')), [
          ('tag`text`', 'tag`text`'),
          ('tag', 'tag'),
          ('tag', '[nameSpan] tag'),
          ('', ''), // Implicit receiver
          ('`text`', '`text`'),
          ('text', '`text`'),
        ]);
      });

      test('should record spans for binary assignment operations', () {
        expect(unparseWithSpan(parseAction('a.b ??= c')), [
          ('a.b ??= c', 'a.b ??= c'),
          ('a.b', 'a.b'),
          ('a.b', '[nameSpan] b'),
          ('a', 'a'),
          ('a', '[nameSpan] a'),
          ('', ''),
          ('c', 'c'),
          ('c', '[nameSpan] c'),
          ('', ' '),
        ]);
        expect(unparseWithSpan(parseAction('a[b] ||= c')), [
          ('a[b] ||= c', 'a[b] ||= c'),
          ('a[b]', 'a[b]'),
          ('a', 'a'),
          ('a', '[nameSpan] a'),
          ('', ''),
          ('b', 'b'),
          ('b', '[nameSpan] b'),
          ('', ''),
          ('c', 'c'),
          ('c', '[nameSpan] c'),
          ('', ' '),
        ]);
      });

      test('should include parenthesis in spans', () {
        void expectSpan(String input) {
          expect(
            unparseWithSpan(parseBinding(input)),
            anyElement(predicate<UnparsedWithSpan>((u) => u.$2 == input)),
            reason: input,
          );
        }

        expectSpan('(foo) && (bar)');
        expectSpan('(foo) || (bar)');
        expectSpan('(foo) === (bar)');
        expectSpan('(foo) <= (bar)');
        expectSpan('(foo) % (bar)');
        expectSpan('(foo) | pipe');
        expectSpan('(foo)()');
        expectSpan('(foo)?.bar');
        expectSpan('(foo | pipe) == false');
        expectSpan('(((foo) && bar) || baz) === true');
      });

      test('should produce correct span for typeof expression', () {
        expect(unparseWithSpan(parseAction('foo = typeof bar')), [
          ('foo = typeof bar', 'foo = typeof bar'),
          ('foo', 'foo'),
          ('foo', '[nameSpan] foo'),
          ('', ''),
          ('typeof bar', 'typeof bar'),
          ('bar', 'bar'),
          ('bar', '[nameSpan] bar'),
          ('', ' '),
        ]);
      });

      test('should record span for a regex with flags', () {
        final ast = parseBinding(r'/^http:\/\/foo\.bar/gim');
        expect(
          unparseWithSpan(ast),
          contains((r'/^http:\/\/foo\.bar/gim', r'/^http:\/\/foo\.bar/gim')),
        );
      });

      test('should record span for literal map keys', () {
        final ast = parseBinding(
            '{one: 1, two: "the number two", three, "four": 4, ...five}');
        final literal = ast.ast as LiteralMap;
        String getSource(ParseSpan span) =>
            ast.source!.substring(span.start, span.end);

        expect(getSource(literal.keys[0].span), 'one');
        expect(getSource(literal.keys[1].span), 'two');
        expect(getSource(literal.keys[2].span), 'three');
        expect(getSource(literal.keys[3].span), '"four"');
        expect(getSource(literal.keys[4].span), '...');
        expect(literal.keys[4], isA<LiteralMapSpreadKey>());
        expect(literal.keys[3].kind, 'property');
        expect((literal.keys[3] as LiteralMapPropertyKey).quoted, isTrue);
      });

      test('should record span for rest arguments in functions', () {
        expect(unparseWithSpan(parseBinding('fn(1, ...foo)')), [
          ('fn(1, ...foo)', 'fn(1, ...foo)'),
          ('fn(1, ...foo)', '[argumentSpan] 1, ...foo'),
          ('fn', 'fn'),
          ('fn', '[nameSpan] fn'),
          ('', ''),
          ('1', '1'),
          ('...foo', '...foo'),
          ('foo', 'foo'),
          ('foo', '[nameSpan] foo'),
          ('', ''),
        ]);
      });

      test('should honor the absolute offset', () {
        final ast = createParser().parseBinding('a.b', getFakeSpan(), 10);
        final read = ast.ast as PropertyRead;
        expect(rawSpan(read.sourceSpan), [10, 13]);
        expect(rawSpan(read.nameSpan), [12, 13]);
        expect([read.span.start, read.span.end], [0, 3]);
        expect(rawSpan(ast.sourceSpan), [10, 13]);
      });
    });

    group('general error handling', () {
      test('should report an unexpected token', () {
        expectActionError('[1,2] trac', "Unexpected token 'trac'");
      });

      test('should report reasonable error for unconsumed tokens', () {
        expectActionError(')', 'Unexpected token ) at column 1 in [)]');
      });

      test('should report a missing expected token', () {
        expectActionError(
            'a(b', 'Missing expected ) at the end of the expression [a(b]');
      });

      test('should format the full error message with location', () {
        final ast =
            createParser().parseAction('a(b', getFakeSpan('my.html'), 0);
        expect(ast.errors.single.msg,
            'Parser Error: Missing expected ) at the end of the expression [a(b] in my.html@0:0');
        expect(ast.errors.single, isA<ParseError>());
        expect(ast.location, 'my.html@0:0');
      });

      test(
          'should report a single error for an `as` expression inside a parenthesized expression',
          () {
        expectActionError(
          r'foo(($event.target as HTMLElement).value)',
          'Missing closing parentheses at column 20',
          1,
        );
      });
    });

    group('parseBinding', () {
      group('pipes', () {
        test('should parse pipes', () {
          checkBinding('a(b | c)', 'a((b | c))');
          checkBinding('a.b(c.d(e) | f)', 'a.b((c.d(e) | f))');
          checkBinding('[1, 2, 3] | a', '([1, 2, 3] | a)');
          checkBinding('{a: 1, "b": 2} | c', '({a: 1, "b": 2} | c)');
          checkBinding('a?.b | c', '(a?.b | c)');
          checkBinding('true | a', '(true | a)');
          checkBinding('a | b:c | d', '((a | b:c) | d)');
          checkBinding('a | b:(c | d)', '(a | b:((c | d)))');
        });

        test('should expose pipe name and args', () {
          final pipe = parseBinding('value | slice:1:end').ast as BindingPipe;
          expect(pipe.name, 'slice');
          expect(pipe.args.length, 2);
          expect(unparse(pipe.args[1]), 'end');
          expect(rawSpan(pipe.nameSpan), [8, 13]);
        });

        group('should parse incomplete pipes', () {
          const cases = <(String, String, String, String)>[
            (
              'should parse missing pipe names: end',
              'a | b | ',
              '((a | b) | )',
              'Unexpected end of input, expected identifier or keyword',
            ),
            (
              'should parse missing pipe names: middle',
              'a | | b',
              '((a | ) | b)',
              'Unexpected token |, expected identifier or keyword',
            ),
            (
              'should parse missing pipe names: start',
              ' | a | b',
              '(( | a) | b)',
              'Unexpected token |',
            ),
            (
              'should parse missing pipe args: end',
              'a | b | c: ',
              '((a | b) | c:)',
              'Unexpected end of expression',
            ),
            (
              'should parse incomplete pipe args',
              'a | b: (a | ) + | c',
              '((a | b:((a | )) + ) | c)',
              'Unexpected token |',
            ),
          ];

          for (final (name, input, output, err) in cases) {
            test(name, () {
              checkBinding(input, output);
              expectBindingError(input, err);
            });
          }

          test(
              'should parse an incomplete pipe with a source span that includes trailing whitespace',
              () {
            const bindingText = 'foo | ';
            final binding = parseBinding(bindingText).ast as BindingPipe;

            // The sourceSpan should include all characters of the input.
            expect(rawSpan(binding.sourceSpan), [0, bindingText.length]);
            // The nameSpan should be positioned at the end of the input.
            expect(rawSpan(binding.nameSpan),
                [bindingText.length, bindingText.length]);
          });
        });

        test('should only allow identifier or keyword as formatter names', () {
          expectBindingError('"Foo"|(', 'identifier or keyword');
          expectBindingError('"Foo"|1234', 'identifier or keyword');
          expectBindingError('"Foo"|"uppercase"', 'identifier or keyword');
          expectBindingError(
              '"Foo"|#privateIdentifier"', 'identifier or keyword');
        });
      });

      test('should store the source in the result', () {
        expect(parseBinding('someExpr').source, 'someExpr');
      });

      test('should report chain expressions and assignments', () {
        expectError(parseBinding('1;2'), 'contain chained expression');
        expectError(parseBinding('a=2'), 'contain assignments');
        expectError(parseBinding('a++'), 'contain assignments');
        expectError(parseBinding('--a'), 'contain assignments');
      });

      test('should report when encountering interpolation', () {
        expectBindingError('{{a.b}}',
            'Got interpolation ({{}}) where expression was expected');
      });

      test('should parse conditional expression', () {
        checkBinding('a < b ? a : b');
      });

      test('should expose object shorthand information in AST', () {
        final ast = createParser().parseBinding('{bla}', getFakeSpan(), 0);
        final map = ast.ast as LiteralMap;
        expect(map.keys.length, 1);
        expect((map.keys[0] as LiteralMapPropertyKey).isShorthandInitialized,
            isTrue);
      });

      group('arrow functions', () {
        test('should parse arrow functions', () {
          checkBinding('a => a');
          checkBinding('(a) => a', 'a => a');
          checkBinding('() => 1');
          checkBinding('(a, b, c, d, e) => a / b + c * d');
          checkBinding('((a, b) => a + b)(1, 2)');
          checkBinding('(a, b) => c => (d, e) => () => a + b + c + d + e');
          checkBinding('() => ({a: 1, b: 2})');
          checkBinding('(a, b) => c = a + b');
          checkBinding('a => a++');
          checkBinding('(a, b) => a + b | pipe', '((a, b) => a + b | pipe)');
        });

        test('should produce spans for the arrow function parameters', () {
          final ast = parseBinding('(foo, bar, baz) => foo + bar + baz');
          final arrowFn = ast.ast as ArrowFunction;
          String getSource(ParseSpan span) =>
              ast.source!.substring(span.start, span.end);

          expect(arrowFn.parameters.map((p) => p.name).toList(),
              ['foo', 'bar', 'baz']);
          expect(getSource(arrowFn.parameters[0].span), 'foo');
          expect(getSource(arrowFn.parameters[1].span), 'bar');
          expect(getSource(arrowFn.parameters[2].span), 'baz');
        });

        test(
            'should produce spans for an unparenthesized parameter inside an interpolation',
            () {
          const template = '{{foo => foo}}';
          final ast = createParser()
              .parseInterpolation(template, getFakeSpan(), 100, null)!;
          final arrowFn =
              (ast.ast as Interpolation).expressions[0] as ArrowFunction;

          expect(ast.errors, isEmpty);
          expect([
            arrowFn.parameters[0].span.start,
            arrowFn.parameters[0].span.end
          ], [
            2,
            5
          ]);
          expect(rawSpan(arrowFn.parameters[0].sourceSpan), [102, 105]);
        });

        test('arrow function validations', () {
          expectBindingError('(a, b) => (a + b | pipe)',
              'Cannot have a pipe in an action expression');
          expectBindingError(
              '() => {}', 'Multi-line arrow functions are not supported');
          expectBindingError('(a b) => a + b', 'Missing expected ,');
          expectBindingError('(, a) => a', 'Unexpected token ,');
          expectBindingError('(a, ) => a', 'Unexpected token )');
          expectBindingError('(a => a + 1',
              'Missing closing parentheses at the end of the expression');
          expectBindingError('a) => a + 1', "Unexpected token ')'");
          expectBindingError('(a) => a. + 1',
              'Unexpected token +, expected identifier or keyword');
          expectBindingError('() => foo(); bar()',
              'Binding expression cannot contain chained expression');
        });
      });
    });

    group('parseTemplateBindings', () {
      List<(String, String?, bool)> humanize(List<TemplateBinding> bindings) {
        return bindings.map((binding) {
          final key = binding.key.source;
          final value = switch (binding) {
            VariableBinding(:final value) => value?.source,
            ExpressionBinding(:final value) => value?.source,
          };
          final keyIsVar = binding is VariableBinding;
          return (key, value, keyIsVar);
        }).toList();
      }

      List<(String, String, String?)> humanizeSpans(
          List<TemplateBinding> bindings, String attr) {
        return bindings.map((binding) {
          final sourceSpan = binding.sourceSpan;
          final key = binding.key;
          final sourceStr = attr.substring(sourceSpan.start, sourceSpan.end);
          final keyStr = attr.substring(key.span.start, key.span.end);
          String? valueStr;
          final AbsoluteSourceSpan? valueSpan = switch (binding) {
            VariableBinding(:final value) => value?.span,
            ExpressionBinding(:final value) => value?.ast.sourceSpan,
          };
          if (valueSpan != null) {
            valueStr = attr.substring(valueSpan.start, valueSpan.end);
          }
          return (sourceStr, keyStr, valueStr);
        }).toList();
      }

      test('should parse key and value', () {
        const cases =
            <(String, String, String?, bool, String, String, String?)>[
          // expression, key, value, VariableBinding, source span, key span, value span
          ('*a=""', 'a', null, false, 'a="', 'a', null),
          ('*a="b"', 'a', 'b', false, 'a="b', 'a', 'b'),
          ('*a-b="c"', 'a-b', 'c', false, 'a-b="c', 'a-b', 'c'),
          ('*a="1+1"', 'a', '1+1', false, 'a="1+1', 'a', '1+1'),
        ];
        for (final (attr, key, value, keyIsVar, sourceSpan, keySpan, valueSpan)
            in cases) {
          final bindings = parseTemplateBindings(attr);
          expect(humanize(bindings), [(key, value, keyIsVar)]);
          expect(humanizeSpans(bindings, attr),
              [(sourceSpan, keySpan, valueSpan)]);
        }
      });

      test('should allow multiple pairs and separators', () {
        expect(humanize(parseTemplateBindings('*a="1 b 2"')),
            [('a', '1', false), ('aB', '2', false)]);
        expect(humanize(parseTemplateBindings('*a="1,b 2"')),
            [('a', '1', false), ('aB', '2', false)]);
      });

      test('should store the templateUrl', () {
        final bindings = parseTemplateBindings('*a="1,b 2"', '/foo/bar.html');
        expect((bindings[0] as ExpressionBinding).value!.location,
            '/foo/bar.html@0:0');
      });

      test('should support common usage of ngIf', () {
        final bindings = parseTemplateBindings(
            '*ngIf="cond | pipe as foo, let x; ngIf as y"');
        expect(humanize(bindings), [
          // [ key, value, VariableBinding ]
          ('ngIf', 'cond | pipe', false),
          ('foo', 'ngIf', true),
          ('x', null, true),
          ('y', 'ngIf', true),
        ]);
      });

      test('should support common usage of ngFor', () {
        var bindings = parseTemplateBindings('*ngFor="let person of people"');
        expect(humanize(bindings), [
          ('ngFor', null, false),
          ('person', null, true),
          ('ngForOf', 'people', false),
        ]);

        bindings = parseTemplateBindings(
          '*ngFor="let item; of items | slice:0:1 as collection, trackBy: func; index as i"',
        );
        expect(humanize(bindings), [
          ('ngFor', null, false),
          ('item', null, true),
          ('ngForOf', 'items | slice:0:1', false),
          ('collection', 'ngForOf', true),
          ('ngForTrackBy', 'func', false),
          ('i', 'index', true),
        ]);

        bindings = parseTemplateBindings(
          '*ngFor="let item, of: [1,2,3] | pipe as items; let i=index, count as len"',
        );
        expect(humanize(bindings), [
          ('ngFor', null, false),
          ('item', null, true),
          ('ngForOf', '[1,2,3] | pipe', false),
          ('items', 'ngForOf', true),
          ('i', 'index', true),
          ('len', 'count', true),
        ]);
      });

      test('should parse pipes', () {
        final bindings = parseTemplateBindings('*key="value|pipe "');
        expect(humanize(bindings), [('key', 'value|pipe', false)]);
        final value = (bindings[0] as ExpressionBinding).value;
        expect(value, isA<ASTWithSource>());
        expect(value!.ast, isA<BindingPipe>());
      });

      test('"let" bindings', () {
        expect(humanize(parseTemplateBindings('*key="let a; let b"')), [
          ('key', null, false),
          ('a', null, true),
          ('b', null, true),
        ]);
        expect(
            humanize(parseTemplateBindings("*key=\"let a=''; let b='';\"")), [
          ('key', null, false),
          ('a', '', true),
          ('b', '', true),
        ]);
        expect(humanize(parseTemplateBindings('*key="let i-a = j-a,"')), [
          ('key', null, false),
          ('i-a', 'j-a', true),
        ]);
        expect(
            humanize(parseTemplateBindings(
                '*directive="let item in expr; let a = b"')),
            [
              ('directive', null, false),
              ('item', null, true),
              ('directiveIn', 'expr', false),
              ('a', 'b', true),
            ]);
      });

      test('"as" bindings', () {
        expect(humanize(parseTemplateBindings('*ngIf="exp as local"')), [
          ('ngIf', 'exp', false),
          ('local', 'ngIf', true),
        ]);
        expect(humanize(parseTemplateBindings('*key="foo, k-b as l-b;"')), [
          ('key', 'foo', false),
          ('l-b', 'k-b', true),
        ]);
      });

      group('source, key, value spans', () {
        test('should map multiple variable declarations via "let"', () {
          const attr = '*key="let item; let i=index; let e=even;"';
          expect(humanizeSpans(parseTemplateBindings(attr), attr), [
            ('key="', 'key', null),
            ('let item; ', 'item', null),
            ('let i=index; ', 'i', 'index'),
            ('let e=even;', 'e', 'even'),
          ]);
        });

        test('should map expression with pipe', () {
          const attr = '*ngIf="cond | pipe as foo, let x; ngIf as y"';
          expect(humanizeSpans(parseTemplateBindings(attr), attr), [
            ('ngIf="cond | pipe ', 'ngIf', 'cond | pipe'),
            ('ngIf="cond | pipe as foo, ', 'foo', 'ngIf'),
            ('let x; ', 'x', null),
            ('ngIf as y', 'y', 'ngIf'),
          ]);
        });

        test('should map variable declaration via "as"', () {
          const attr =
              '*ngFor="let item; of items | slice:0:1 as collection, trackBy: func; index as i"';
          expect(humanizeSpans(parseTemplateBindings(attr), attr), [
            ('ngFor="', 'ngFor', null),
            ('let item; ', 'item', null),
            ('of items | slice:0:1 ', 'of', 'items | slice:0:1'),
            ('of items | slice:0:1 as collection, ', 'collection', 'of'),
            ('trackBy: func; ', 'trackBy', 'func'),
            ('index as i', 'i', 'index'),
          ]);
        });

        test('should report unexpected token when encountering interpolation',
            () {
          expectParseTemplateBindingsError(
            '*ngIf="name && {{name}}"',
            'Parser Error: Unexpected token {, expected identifier, keyword, or string at column 10 in [name && {{name}}] in foo.html@0:0',
          );
        });
      });
    });

    group('parseInterpolation', () {
      test('should return null if no interpolation', () {
        expect(parseInterpolation('nothing'), isNull);
      });

      test('should not parse malformed interpolations as strings', () {
        final ast =
            parseInterpolation('{{a}} {{example}<!--->}')!.ast as Interpolation;
        expect(ast.strings, ['', ' {{example}<!--->}']);
        expect(ast.expressions.length, 1);
        expect((ast.expressions[0] as PropertyRead).name, 'a');
      });

      test('should parse no prefix/suffix interpolation', () {
        final ast = parseInterpolation('{{a}}')!.ast as Interpolation;
        expect(ast.strings, ['', '']);
        expect(ast.expressions.length, 1);
        expect((ast.expressions[0] as PropertyRead).name, 'a');
      });

      test('should parse interpolation inside quotes', () {
        final ast = parseInterpolation('"{{a}}"')!.ast as Interpolation;
        expect(ast.strings, ['"', '"']);
      });

      test(
          'should parse interpolation with interpolation characters inside quotes',
          () {
        checkInterpolation('{{"{{a}}"}}', '{{ "{{a}}" }}');
        checkInterpolation('{{"{{"}}', '{{ "{{" }}');
        checkInterpolation('{{"}}"}}', '{{ "}}" }}');
      });

      test('should parse interpolation with escaped quotes and backslashes',
          () {
        checkInterpolation(
            r"{{'It\'s just Angular'}}", '{{ "It\'s just Angular" }}');
        checkInterpolation(
            r"{{'It\'s }} just Angular'}}", '{{ "It\'s }} just Angular" }}');
        checkInterpolation(r"{{foo.split('\\')}}", r'{{ foo.split("\") }}');
      });

      test('should not parse interpolation with mismatching quotes', () {
        expect(parseInterpolation('{{ "{{a}}\' }}'), isNull);
      });

      test('should parse prefix/suffix with multiple interpolation', () {
        const originalExp = 'before {{ a }} middle {{ b }} after';
        final ast = parseInterpolation(originalExp)!.ast;
        expect(unparse(ast), originalExp);
        validate(ast);
      });

      test('should report empty interpolation expressions', () {
        expectError(
          parseInterpolation('{{}}')!,
          'Blank expressions are not allowed in interpolated strings',
        );
        expectError(
          parseInterpolation('foo {{  }}')!,
          'Parser Error: Blank expressions are not allowed in interpolated strings',
        );
        final parsed = parseInterpolation('{{}}')!.ast as Interpolation;
        expect(parsed.expressions.length, 1);
        expect(parsed.expressions[0], isA<EmptyExpr>());
      });

      test('should parse expressions', () {
        checkInterpolation('{{ a < b ? a : b }}');
        checkInterpolation(
            "{{ 'foo' +\n 'bar' +\r 'baz' }}", '{{ "foo" + "bar" + "baz" }}');
      });

      group('comments', () {
        test('should ignore comments in interpolation expressions', () {
          checkInterpolation('{{a //comment}}', '{{ a }}');
          checkInterpolation('{{ "a//b" //comment }}', '{{ "a//b" }}');
          checkInterpolation(
              r"{{ 'it\'s // here' //comment }}", '{{ "it\'s // here" }}');
          checkInterpolation('"{{name // " }}"', '"{{ name }}"');
        });

        test('should error when interpolation only contains a comment', () {
          expectError(
            parseInterpolation('{{ // foobar  }}')!,
            'Parser Error: Interpolation expression cannot only contain a comment at column 0 in [{{ // foobar  }}]',
          );
        });
      });

      test('parseInterpolationExpression should wrap a single expression', () {
        final ast = createParser()
            .parseInterpolationExpression('a + b', getFakeSpan(), 0);
        final interpolation = ast.ast as Interpolation;
        expect(interpolation.strings, ['', '']);
        expect(unparse(interpolation.expressions.single), 'a + b');
      });
    });

    group('interpolated tokens', () {
      // `&{{a}}` is the decoded value of the template text `&amp;{{a}}`.
      final tokens = <ExpressionInterpolatedToken>[
        _FakeToken(['&', '&amp;'], _span(0, 5), isEncodedEntity: true),
        _FakeToken(['{{', 'a', '}}'], _span(5, 10)),
        _FakeToken([''], _span(10, 10)),
      ];

      test(
          'should map offsets of the decoded input back to the original template',
          () {
        final split = createParser()
            .splitInterpolation('&{{a}}', getFakeSpan(), [], tokens);
        expect(split.offsets, [7]);
        expect(split.strings.map((s) => s.text).toList(), ['&', '']);
        expect(split.expressions.single.text, 'a');
      });

      test(
          'should use the token span and original offsets when parsing expressions',
          () {
        final ast = createParser()
            .parseInterpolation('&{{a}}', getFakeSpan(), 0, tokens)!;
        final read =
            (ast.ast as Interpolation).expressions.single as PropertyRead;
        expect(read.name, 'a');
        expect([read.span.start, read.span.end], [7, 8]);
      });
    });

    group('parseSimpleBinding', () {
      test('should parse a field access', () {
        final p = parseSimpleBinding('name');
        expect(unparse(p), 'name');
        validate(p);
      });

      test('should report when encountering pipes', () {
        expectError(validate(parseSimpleBinding('a | somePipe')),
            'Host binding expression cannot contain pipes');
        expectError(
          validate(parseSimpleBinding('(hasId | myPipe) ? "my-id" : ""')),
          'Host binding expression cannot contain pipes',
        );
        expectError(
          validate(parseSimpleBinding('idService?.getId(true, id | myPipe)')),
          'Host binding expression cannot contain pipes',
        );
        expectError(validate(parseSimpleBinding('[id | myPipe]!')),
            'Host binding expression cannot contain pipes');
      });

      test('should report when encountering field write or update operators',
          () {
        expectError(validate(parseSimpleBinding('a = b')),
            'Bindings cannot contain assignments');
        expectError(validate(parseSimpleBinding('a++')),
            'Bindings cannot contain assignments');
      });
    });

    group('wrapLiteralPrimitive', () {
      test('should wrap a literal primitive', () {
        expect(
            unparse(
                validate(createParser().wrapLiteralPrimitive('foo', '', 0))),
            '"foo"');
      });
    });

    group('error recovery', () {
      void recover(String text, [String? expected]) {
        final expr = validate(parseAction(text));
        expect(unparse(expr), expected ?? text);
      }

      test('should be able to recover from an extra paren',
          () => recover('((a)))', '((a))'));
      test('should be able to recover from an extra bracket',
          () => recover('[[a]]]', '[[a]]'));
      test('should be able to recover from a missing )',
          () => recover('(a;b', '(a); b;'));
      test('should be able to recover from a missing ]',
          () => recover('[a,b', '[a, b]'));
      test('should be able to recover from a missing selector',
          () => recover('a.'));
      test(
          'should be able to recover from a missing selector in a array literal',
          () => recover('[[a.], b, c]'));

      test('should recover from parenthesized `as` expressions', () {
        recover(r'foo(($event.target as HTMLElement).value)',
            r'foo(($event.target).value)');
        recover('foo(((bar as HTMLElement) as Something).value)',
            'foo(((bar)).value)');
      });

      test(
          'should be able to recover from a broken expression in a template literal',
          () {
        recover(r'`before ${expr.}`', r'`before ${expr.}`');
        recover(r'`before ${expr.} after`', r'`before ${expr.} after`');
      });
    });

    group('offsets', () {
      test('should retain the offsets of an interpolation', () {
        final interpolations = splitInterpolation('{{a}}  {{b}}  {{c}}');
        expect(interpolations.offsets, [2, 9, 16]);
      });

      test(
          'should retain the offsets into the expression AST of interpolations',
          () {
        final source = parseInterpolation('{{a}}  {{b}}  {{c}}')!;
        final interpolation = source.ast as Interpolation;
        expect(interpolation.expressions.map((e) => e.span.start).toList(),
            [2, 9, 16]);
      });
    });
  });
}

class _FakeToken implements ExpressionInterpolatedToken {
  _FakeToken(this.parts, this.sourceSpan, {this.isEncodedEntity = false});

  @override
  final List<String> parts;
  @override
  final ParseSourceSpan sourceSpan;
  @override
  final bool isEncodedEntity;
}

ParseSourceSpan _span(int start, int end) {
  final file = ParseSourceFile('&amp;{{a}}', 'tokens.html');
  return ParseSourceSpan(
      ParseLocation(file, start, 0, start), ParseLocation(file, end, 0, end));
}

Parser createParser() {
  return Parser(Lexer());
}

ASTWithSource parseAction(String text) {
  return createParser().parseAction(text, getFakeSpan(), 0);
}

ASTWithSource parseBinding(String text) {
  return createParser().parseBinding(text, getFakeSpan(), 0);
}

List<TemplateBinding> parseTemplateBindings(String attribute,
    [String templateUrl = 'foo.html']) {
  final result = _parseTemplateBindings(attribute, templateUrl);
  expect(result.errors, isEmpty);
  expect(result.warnings, isEmpty);
  return result.templateBindings;
}

void expectParseTemplateBindingsError(String attribute, String error) {
  final result = _parseTemplateBindings(attribute, 'foo.html');
  expect(result.errors[0].msg, error);
}

TemplateBindingParseResult _parseTemplateBindings(
    String attribute, String templateUrl) {
  final match = RegExp(r'^\*(.+)="(.*)"$').firstMatch(attribute);
  expect(match, isNotNull,
      reason: 'failed to extract key and value from $attribute');
  final key = match!.group(1)!;
  final value = match.group(2)!;
  const absKeyOffset = 1; // skip the * prefix
  final absValueOffset = attribute.indexOf('=') + '="'.length;
  final parser = createParser();
  return parser.parseTemplateBindings(
    key,
    value,
    getFakeSpan(templateUrl),
    absKeyOffset,
    absValueOffset,
  );
}

ASTWithSource? parseInterpolation(String text) {
  return createParser().parseInterpolation(text, getFakeSpan(), 0, null);
}

SplitInterpolation splitInterpolation(String text) {
  return createParser().splitInterpolation(text, getFakeSpan(), [], null);
}

ASTWithSource parseSimpleBinding(String text) {
  return createParser().parseSimpleBinding(text, getFakeSpan(), 0);
}

void checkInterpolation(String exp, [String? expected]) {
  final ast = parseInterpolation(exp);
  expected ??= exp;
  if (ast == null) {
    fail('Failed to parse expression "$exp"');
  }
  expect(unparse(ast), expected);
  validate(ast);
}

void checkBinding(String exp, [String? expected]) {
  final ast = parseBinding(exp);
  expected ??= exp;
  expect(unparse(ast), expected, reason: exp);
  validate(ast);
}

void checkAction(String exp, [String? expected]) {
  final ast = parseAction(exp);
  expected ??= exp;
  expect(unparse(ast), expected, reason: exp);
  validate(ast);
}

void expectError(ASTWithSource ast, String message, [int? errorCount]) {
  if (errorCount != null) {
    expect(ast.errors.length, errorCount);
  } else {
    expect(ast.errors, isNotEmpty);
  }

  for (final error in ast.errors) {
    if (error.msg.contains(message)) {
      return;
    }
  }
  final errMsgs = ast.errors.map((err) => err.msg).join('\n');
  fail(
      'Expected an error containing "$message" to be reported, but got the errors:\n$errMsgs');
}

void expectActionError(String text, String message, [int? errorCount]) {
  expectError(validate(parseAction(text)), message, errorCount);
}

void expectBindingError(String text, String message, [int? errorCount]) {
  expectError(validate(parseBinding(text)), message, errorCount);
}

/// Check that a malformed action parses to a recovered AST while emitting an error.
void checkActionWithError(String text, String expected, String error) {
  checkAction(text, expected);
  expectActionError(text, error);
}

List<int> rawSpan(AbsoluteSourceSpan span) {
  return [span.start, span.end];
}
