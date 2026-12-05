// Ported from angular/packages/localize/src/utils/test/translations_spec.ts
import 'package:ngx_next/localize.dart';
import 'package:test/test.dart';

typedef Parts = (TemplateStringsArray, List<Object?>);

/// TS: the `parts` tag function (cooked == raw for these literals).
Parts parts(List<String> cooked, [List<Object?> substitutions = const []]) =>
    (makeTemplateObject(cooked, cooked), substitutions);

void expectParts(Parts actual, Parts expected) {
  expect(actual.$1.cooked, expected.$1.cooked);
  expect(actual.$1.raw, expected.$1.raw);
  expect(actual.$2, expected.$2);
}

Map<String, ParsedTranslation> parseTranslations(Map<String, TargetMessage> translations) {
  final parsedTranslations = <String, ParsedTranslation>{};
  translations.forEach((key, value) {
    parsedTranslations[computeMsgId(key, '')] = parseTranslation(value);
  });
  return parsedTranslations;
}

Parts doTranslate(Map<String, TargetMessage> translations, Parts message) =>
    translate(parseTranslations(translations), message.$1, message.$2);

Matcher throwsWithMessage(String message) =>
    throwsA(predicate((Object? e) => e.toString() == message, 'error with message "$message"'));

void main() {
  group('utils', () {
    group('makeTemplateObject', () {
      test('should return an array containing the cooked items', () {
        final template =
            makeTemplateObject(['cooked-a', 'cooked-b', 'cooked-c'], ['raw-a', 'raw-b', 'raw-c']);
        expect(template.cooked, ['cooked-a', 'cooked-b', 'cooked-c']);
        expect([for (var i = 0; i < template.length; i++) template[i]],
            ['cooked-a', 'cooked-b', 'cooked-c']);
      });

      test('should return an array that has a raw property containing the raw items', () {
        final template =
            makeTemplateObject(['cooked-a', 'cooked-b', 'cooked-c'], ['raw-a', 'raw-b', 'raw-c']);
        expect(template.raw, ['raw-a', 'raw-b', 'raw-c']);
      });
    });

    group('makeParsedTranslation()', () {
      test('should compute a template object from the parts', () {
        final messageParts = makeParsedTranslation(['a', 'b', 'c'], ['ph1', 'ph2']).messageParts;
        expect(messageParts.cooked, ['a', 'b', 'c']);
        expect(messageParts.raw, ['a', 'b', 'c']);
      });

      test('should include the placeholder names', () {
        expect(makeParsedTranslation(['a', 'b', 'c'], ['ph1', 'ph2']).placeholderNames,
            ['ph1', 'ph2']);
      });

      test('should compute the message string from the parts and placeholder names', () {
        expect(makeParsedTranslation(['a', 'b', 'c'], ['ph1', 'ph2']).text, r'a{$ph1}b{$ph2}c');
      });

      test('should strip replacement characters from message parts', () {
        final translation = makeParsedTranslation(['a\uFFFD#1', 'b\uFFFD*1:1'], ['ph1']);
        expect(translation.messageParts.cooked, ['a#1', 'b*1:1']);
        expect(translation.messageParts.raw, ['a#1', 'b*1:1']);
        expect(translation.text, r'a#1{$ph1}b*1:1');
      });
    });

    group('parseTranslation', () {
      test('should extract the messageParts as a TemplateStringsArray', () {
        final translation = parseTranslation(r'a{$one}b{$two}c');
        expect(translation.messageParts.cooked, ['a', 'b', 'c']);
        expect(translation.messageParts.raw, ['a', 'b', 'c']);
      });

      test('should extract the messageParts with leading expression as a TemplateStringsArray', () {
        final translation = parseTranslation(r'{$one}a{$two}b');
        expect(translation.messageParts.cooked, ['', 'a', 'b']);
        expect(translation.messageParts.raw, ['', 'a', 'b']);
      });

      test('should extract the messageParts with trailing expression as a TemplateStringsArray', () {
        final translation = parseTranslation(r'a{$one}b{$two}');
        expect(translation.messageParts.cooked, ['a', 'b', '']);
        expect(translation.messageParts.raw, ['a', 'b', '']);
      });

      test('should extract the messageParts with escaped characters as a TemplateStringsArray', () {
        final translation = parseTranslation('a{\$one}\nb\n{\$two}c');
        expect(translation.messageParts.cooked, ['a', '\nb\n', 'c']);
        // `messageParts.raw` are not actually escaped as they are not generally used by `$localize`.
        // See the "escaped placeholders" test below...
        expect(translation.messageParts.raw, ['a', '\nb\n', 'c']);
      });

      test('should extract the messageParts with escaped placeholders as a TemplateStringsArray', () {
        final translation = parseTranslation(r'a{$one}:marker:b{$two}c');
        expect(translation.messageParts.cooked, ['a', ':marker:b', 'c']);
        // A `messagePart` that starts with a placeholder marker does get escaped in
        // `messageParts.raw` as this is used by `$localize`.
        expect(translation.messageParts.raw, ['a', '\\:marker:b', 'c']);
      });

      test('should extract the placeholder names, in order', () {
        final translation = parseTranslation(r'a{$one}b{$two}c');
        expect(translation.placeholderNames, ['one', 'two']);
      });

      test('should handle a translation with no substitutions', () {
        final translation = parseTranslation('abc');
        expect(translation.messageParts.cooked, ['abc']);
        expect(translation.messageParts.raw, ['abc']);
        expect(translation.placeholderNames, <String>[]);
      });

      test('should handle a translation with only substitutions', () {
        final translation = parseTranslation(r'{$one}{$two}');
        expect(translation.messageParts.cooked, ['', '', '']);
        expect(translation.messageParts.raw, ['', '', '']);
        expect(translation.placeholderNames, ['one', 'two']);
      });

      test('should strip replacement characters from message parts', () {
        final translation = parseTranslation('a\uFFFD#1{\$one}\uFFFD:marker:b\uFFFD');
        expect(translation.messageParts.cooked, ['a#1', ':marker:b']);
        expect(translation.messageParts.raw, ['a#1', '\\:marker:b']);
        expect(translation.text, r'a#1{$one}:marker:b');
      });
    });

    group('translate', () {
      test('should throw an error if there is no matching translation', () {
        expect(
          () => doTranslate({}, parts(['abc'])),
          throwsWithMessage('No translation found for "2674653928643152084" ("abc").'),
        );
        expect(
          () => doTranslate({}, parts([':@@customId:abc'])),
          throwsWithMessage('No translation found for "customId" ("abc").'),
        );
        expect(
          () => doTranslate(
            {},
            parts([':\u241Fd42e3c2d3aa340581d42f53c46eb49ecb3d3beb4\u241F3896949568605777881:abc']),
          ),
          throwsWithMessage(
            'No translation found for "2674653928643152084" ["d42e3c2d3aa340581d42f53c46eb49ecb3d3beb4", "3896949568605777881"] ("abc").',
          ),
        );
        expect(
          () => doTranslate({}, parts([':meaning|:abc'])),
          throwsWithMessage('No translation found for "1071947593002928768" ("abc" - "meaning").'),
        );
        expect(
          () => doTranslate({}, parts(['abc'])),
          throwsA(predicate(isMissingTranslationError)),
        );
      });

      test(
          'should throw an error if the translation contains placeholders that are not in the message',
          () {
        expect(
          () => doTranslate(
              {r'abc{$INTERPOLATION}def': r'a{$PH}bc'}, parts(['abc', ':INTERPOLATION:def'], [1 + 2])),
          throwsWithMessage(
            r'There is a placeholder name mismatch with the translation provided for the message "8986527425650846693" ("abc{$INTERPOLATION}def").'
            '\n'
            'The translation contains a placeholder with name PH, which does not exist in the message.',
          ),
        );
      });

      test('should substitute a placeholder whose name shadows an Object.prototype member', () {
        expectParts(
          doTranslate(
            {r'abc{$hasOwnProperty}def': r'abc{$hasOwnProperty}def'},
            parts(['abc', ':hasOwnProperty:def'], [1 + 2]),
          ),
          parts(['abc', 'def'], [3]),
        );
      });

      test('(with identity translations) should render template literals as-is', () {
        final translations = {
          'abc': 'abc',
          r'abc{$PH}': r'abc{$PH}',
          r'abc{$PH}def': r'abc{$PH}def',
          r'abc{$PH}def{$PH_1}': r'abc{$PH}def{$PH_1}',
          r'Hello, {$PH}!': r'Hello, {$PH}!',
        };
        expectParts(doTranslate(translations, parts(['abc'])), parts(['abc']));
        expectParts(doTranslate(translations, parts(['abc', ''], [1 + 2 + 3])),
            parts(['abc', ''], [1 + 2 + 3]));
        expectParts(doTranslate(translations, parts(['abc', 'def'], [1 + 2 + 3])),
            parts(['abc', 'def'], [1 + 2 + 3]));
        expectParts(
          doTranslate(translations, parts(['abc', 'def', ''], [1 + 2 + 3, 4 + 5 + 6])),
          parts(['abc', 'def', ''], [1 + 2 + 3, 4 + 5 + 6]),
        );
        String getName() => 'World';
        expectParts(doTranslate(translations, parts(['Hello, ', '!'], [getName()])),
            parts(['Hello, ', '!'], ['World']));
      });

      test(
          '(with upper-casing translations) should render template literals with messages upper-cased',
          () {
        final translations = {
          'abc': 'ABC',
          r'abc{$PH}': r'ABC{$PH}',
          r'abc{$PH}def': r'ABC{$PH}DEF',
          r'abc{$PH}def{$PH_1}': r'ABC{$PH}DEF{$PH_1}',
          r'Hello, {$PH}!': r'HELLO, {$PH}!',
        };
        expectParts(doTranslate(translations, parts(['abc'])), parts(['ABC']));
        expectParts(doTranslate(translations, parts(['abc', ''], [1 + 2 + 3])),
            parts(['ABC', ''], [1 + 2 + 3]));
        expectParts(doTranslate(translations, parts(['abc', 'def'], [1 + 2 + 3])),
            parts(['ABC', 'DEF'], [1 + 2 + 3]));
        expectParts(
          doTranslate(translations, parts(['abc', 'def', ''], [1 + 2 + 3, 4 + 5 + 6])),
          parts(['ABC', 'DEF', ''], [1 + 2 + 3, 4 + 5 + 6]),
        );
        String getName() => 'World';
        expectParts(doTranslate(translations, parts(['Hello, ', '!'], [getName()])),
            parts(['HELLO, ', '!'], ['World']));
      });

      test(
          '(with translations to reverse expressions) should render template literals with expressions reversed',
          () {
        final translations = {
          r'abc{$PH}def{$PH_1} - Hello, {$PH_2}!': r'abc{$PH_2}def{$PH_1} - Hello, {$PH}!',
        };
        String getName() => 'World';
        expectParts(
          doTranslate(translations,
              parts(['abc', 'def', ' - Hello, ', '!'], [1 + 2 + 3, 4 + 5 + 6, getName()])),
          parts(['abc', 'def', ' - Hello, ', '!'], ['World', 4 + 5 + 6, 1 + 2 + 3]),
        );
      });

      test(
          '(with translations to remove expressions) should render template literals with expressions removed',
          () {
        final translations = {
          r'abc{$PH}def{$PH_1} - Hello, {$PH_2}!': r'abc{$PH} - Hello, {$PH_2}!',
        };
        String getName() => 'World';
        expectParts(
          doTranslate(translations,
              parts(['abc', 'def', ' - Hello, ', '!'], [1 + 2 + 3, 4 + 5 + 6, getName()])),
          parts(['abc', ' - Hello, ', '!'], [1 + 2 + 3, 'World']),
        );
      });
    });
  });
}
