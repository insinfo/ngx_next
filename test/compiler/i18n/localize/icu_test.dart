import 'package:ngx_next/localize.dart';
import 'package:test/test.dart';

/// A plural function that distinguishes `one`, `few` (2..4) and `other`.
String slavicLike(num n) => n == 1 ? 'one' : (n >= 2 && n <= 4 ? 'few' : 'other');

void main() {
  group('ICU runtime', () {
    group('parsing', () {
      test('parses a plural ICU with exact and category cases', () {
        final icu = parseIcuMessage('{VAR_PLURAL, plural, =0 {none} =1 {one item} other {many}}')!;
        expect(icu.type, IcuType.plural);
        expect(icu.expression, 'VAR_PLURAL');
        // `=N` keys are normalised to `N`, like Angular's runtime.
        expect(icu.keys, ['0', '1', 'other']);
        expect((icu.cases[1].nodes.single as IcuText).value, 'one item');
      });

      test('parses a select ICU and keeps keys as written', () {
        final icu = parseIcuMessage('{VAR_SELECT, select, male {he} female {she} other {they}}')!;
        expect(icu.type, IcuType.select);
        expect(icu.keys, ['male', 'female', 'other']);
      });

      test('parses placeholders and nested ICUs inside cases', () {
        final icu = parseIcuMessage(
          '{VAR_PLURAL, plural, =0 {none} other {{START_BOLD_TEXT}many{CLOSE_BOLD_TEXT} '
          '{VAR_SELECT, select, a {A} other {B}}}}',
        )!;
        final other = icu.cases[1].nodes;
        expect(other[0], isA<IcuPlaceholderRef>().having((p) => p.name, 'name', 'START_BOLD_TEXT'));
        expect(other[1], isA<IcuText>().having((p) => p.value, 'value', 'many'));
        expect(other[2], isA<IcuPlaceholderRef>().having((p) => p.name, 'name', 'CLOSE_BOLD_TEXT'));
        expect(other[3], isA<IcuText>().having((p) => p.value, 'value', ' '));
        final nested = other[4] as IcuMessage;
        expect(nested.type, IcuType.select);
        expect(nested.expression, 'VAR_SELECT');
        expect(nested.keys, ['a', 'other']);
      });

      test('accepts the `{\$NAME}` placeholder spelling', () {
        final nodes = parseIcuText(r'a {$PH} b');
        expect(nodes[1], isA<IcuPlaceholderRef>().having((p) => p.name, 'name', 'PH'));
      });

      test('does not treat other ICU types as ICU expressions (like Angular)', () {
        expect(parseIcuMessage('{VAR, selectordinal, one {1st} other {nth}}'), isNull);
      });

      test('returns null for text that is not a single ICU', () {
        expect(parseIcuMessage('abc'), isNull);
        expect(parseIcuMessage('a {VAR_PLURAL, plural, other {x}}'), isNull);
        expect(parseIcuMessage('  {VAR_PLURAL, plural, other {x}}  '), isNotNull);
      });

      test('caches parsed texts', () {
        const text = '{VAR_PLURAL, plural, other {x}}';
        expect(identical(parseIcuText(text), parseIcuText(text)), isTrue);
      });
    });

    group('case selection (getCaseIndex)', () {
      final plural =
          parseIcuMessage('{VAR_PLURAL, plural, =0 {none} =1 {exactly one} one {one} other {n}}')!;

      test('prefers an exact `=N` match', () {
        expect(plural.caseIndex(0, pluralFn: slavicLike), 0);
        expect(plural.caseIndex(1, pluralFn: slavicLike), 1);
      });

      test('falls back to the plural category, then `other`', () {
        final icu = parseIcuMessage('{VAR_PLURAL, plural, one {one} few {few} other {other}}')!;
        expect(icu.select(1, pluralFn: slavicLike)!.key, 'one');
        expect(icu.select(3, pluralFn: slavicLike)!.key, 'few');
        expect(icu.select(7, pluralFn: slavicLike)!.key, 'other');
        final noFew = parseIcuMessage('{VAR_PLURAL, plural, one {one} other {other}}')!;
        expect(noFew.select(3, pluralFn: slavicLike)!.key, 'other');
      });

      test('uses parseInt of the value for the plural category', () {
        final icu = parseIcuMessage('{VAR_PLURAL, plural, one {one} other {other}}')!;
        // `1.5` is not an exact case; parseInt('1.5') is 1 -> `one` (Angular behaviour).
        expect(icu.select(1.5, pluralFn: slavicLike)!.key, 'one');
        // Doubles stringify like JS numbers: 1.0 -> "1".
        final exact = parseIcuMessage('{VAR_PLURAL, plural, =1 {exact} other {other}}')!;
        expect(exact.select(1.0, pluralFn: slavicLike)!.key, '1');
      });

      test('uses the locale plural rules by default', () {
        final icu = parseIcuMessage('{VAR_PLURAL, plural, one {one} other {other}}')!;
        expect(icu.select(1, locale: 'en')!.key, 'one');
        expect(icu.select(2, locale: 'en')!.key, 'other');
        expect(pluralFnForLocale('en')(1), 'one');
      });

      test('select uses the exact case, then `other`', () {
        final icu = parseIcuMessage('{VAR_SELECT, select, male {he} other {they}}')!;
        expect(icu.select('male')!.key, 'male');
        expect(icu.select('female')!.key, 'other');
      });

      test('returns null when nothing matches', () {
        final icu = parseIcuMessage('{VAR_SELECT, select, male {he}}')!;
        expect(icu.caseIndex('female'), isNull);
        expect(icu.render({'VAR_SELECT': 'female'}), '');
      });
    });

    group('rendering', () {
      test('renders the selected case with placeholders and nested ICUs', () {
        const text = 'You have {VAR_PLURAL, plural, =0 {no messages} '
            'other {{START_BOLD_TEXT}{INTERPOLATION}{CLOSE_BOLD_TEXT} messages from '
            '{VAR_SELECT, select, male {him} other {them}}}}.';
        final params = <String, Object?>{
          'START_BOLD_TEXT': '<b>',
          'CLOSE_BOLD_TEXT': '</b>',
          'INTERPOLATION': 5,
          'VAR_PLURAL': 5,
          'VAR_SELECT': 'male',
        };
        expect(renderIcuText(text, params, locale: 'en'), 'You have <b>5</b> messages from him.');
        expect(renderIcuText(text, {...params, 'VAR_PLURAL': 0}, locale: 'en'),
            'You have no messages.');
      });

      test('keeps `#` literal and unknown placeholders as written', () {
        final icu = parseIcuMessage('{VAR_PLURAL, plural, other {# items {UNKNOWN}}}')!;
        expect(icu.render({'VAR_PLURAL': 3}, pluralFn: slavicLike), '# items {UNKNOWN}');
      });
    });
  });
}
