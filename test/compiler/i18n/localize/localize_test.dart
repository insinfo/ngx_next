// Ported from angular/packages/localize/src/localize/test/localize_spec.ts
import 'package:ngx_next/localize.dart';
import 'package:test/test.dart';

/// A tagged template literal whose raw strings equal the cooked ones.
TemplateStringsArray t(List<String> cooked, [List<String>? raw]) =>
    TemplateStringsArray(cooked, raw ?? cooked);

(TemplateStringsArray, List<Object?>) identityTranslate(
  TemplateStringsArray messageParts,
  List<Object?> expressions,
) =>
    (messageParts, expressions);

(TemplateStringsArray, List<Object?>) upperCaseTranslate(
  TemplateStringsArray messageParts,
  List<Object?> expressions,
) =>
    (
      makeTemplateObject(
        [for (final part in messageParts.cooked) part.toUpperCase()],
        [for (final part in messageParts.raw) part.toUpperCase()],
      ),
      expressions,
    );

(TemplateStringsArray, List<Object?>) reverseTranslate(
  TemplateStringsArray messageParts,
  List<Object?> expressions,
) =>
    (messageParts, expressions.reversed.toList());

void main() {
  group(r'$localize tag', () {
    group('with no `translate()` defined (the default)', () {
      test('should render template literals as-is', () {
        expect($localize.translate, isNull);
        expect($localize(t(['abc'])), 'abc');
        expect($localize(t(['abc', '']), [1 + 2 + 3]), 'abc6');
        expect($localize(t(['abc', 'def']), [1 + 2 + 3]), 'abc6def');
        expect($localize(t(['abc', 'def', '']), [1 + 2 + 3, 4 + 5 + 6]), 'abc6def15');
        String getName() => 'World';
        expect($localize(t(['Hello, ', '!']), [getName()]), 'Hello, World!');
      });

      test('should strip metadata block from message parts', () {
        expect($localize.translate, isNull);
        expect($localize(t([':meaning|description@@custom-id:abcdef'])), 'abcdef');
      });

      test('should ignore escaped metadata block marker', () {
        expect($localize.translate, isNull);
        expect($localize(t([':abc:def'], ['\\:abc:def'])), ':abc:def');
      });

      test('should strip metadata block containing escaped block markers', () {
        expect($localize.translate, isNull);
        expect($localize(t([':abc:def:content'], [':abc\\:def:content'])), 'content');
      });

      test('should strip placeholder names from message parts', () {
        expect($localize.translate, isNull);
        expect($localize(t(['abc', ':ph1:def', ':ph2:']), [1 + 2 + 3, 4 + 5 + 6]), 'abc6def15');
      });

      test('should ignore escaped placeholder name marker', () {
        expect($localize.translate, isNull);
        expect(
          $localize(
            t(['abc', ':ph1:def', ':ph2:'], ['abc', '\\:ph1:def', '\\:ph2:']),
            [1 + 2 + 3, 4 + 5 + 6],
          ),
          'abc6:ph1:def15:ph2:',
        );
      });

      // ngx-specific: substitutions follow JS template literal stringification.
      test('should stringify substitutions like a JS template literal', () {
        expect($localize(t(['a', 'b', 'c', 'd', '']), [1.0, 2.5, null, true]), 'a1b2.5cnulldtrue');
        expect($localize(t(['a', 'b'])), 'aundefinedb');
      });
    });

    group('with `translate()` defined as an identity', () {
      setUp(() => $localize.translate = identityTranslate);
      tearDown(() => $localize.translate = null);

      test('should render template literals as-is', () {
        expect($localize(t(['abc'])), 'abc');
        expect($localize(t(['abc', '']), [1 + 2 + 3]), 'abc6');
        expect($localize(t(['abc', 'def']), [1 + 2 + 3]), 'abc6def');
        expect($localize(t(['abc', 'def', '']), [1 + 2 + 3, 4 + 5 + 6]), 'abc6def15');
        String getName() => 'World';
        expect($localize(t(['Hello, ', '!']), [getName()]), 'Hello, World!');
      });
    });

    group('with `translate()` defined to upper-case messageParts', () {
      setUp(() => $localize.translate = upperCaseTranslate);
      tearDown(() => $localize.translate = null);

      test('should render template literals with messages upper-cased', () {
        expect($localize(t(['abc'])), 'ABC');
        expect($localize(t(['abc', '']), [1 + 2 + 3]), 'ABC6');
        expect($localize(t(['abc', 'def']), [1 + 2 + 3]), 'ABC6DEF');
        expect($localize(t(['abc', 'def', '']), [1 + 2 + 3, 4 + 5 + 6]), 'ABC6DEF15');
        String getName() => 'World';
        expect($localize(t(['Hello, ', '!']), [getName()]), 'HELLO, World!');
      });
    });

    group('with `translate()` defined to reverse expressions', () {
      setUp(() => $localize.translate = reverseTranslate);
      tearDown(() => $localize.translate = null);

      test('should render template literals with expressions reversed', () {
        String getName() => 'World';
        expect(
          $localize(t(['abc', 'def', ' - Hello, ', '!']), [1 + 2 + 3, 4 + 5 + 6, getName()]),
          'abcWorlddef15 - Hello, 6!',
        );
      });
    });
  });
}
