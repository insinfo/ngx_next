// Ported from angular/packages/localize/test/translate_spec.ts
import 'package:ngx_next/localize.dart';
import 'package:test/test.dart';

TemplateStringsArray t(List<String> cooked) => TemplateStringsArray(cooked, cooked);

Map<MessageId, TargetMessage> computeIds(Map<MessageId, TargetMessage> translations) => {
      for (final entry in translations.entries) computeMsgId(entry.key, ''): entry.value,
    };

void main() {
  group(r'$localize tag with translations', () {
    group('identities', () {
      setUp(() {
        loadTranslations(computeIds({
          'abc': 'abc',
          r'abc{$PH}': r'abc{$PH}',
          r'abc{$PH}def': r'abc{$PH}def',
          r'abc{$PH}def{$PH_1}': r'abc{$PH}def{$PH_1}',
          r'Hello, {$PH}!': r'Hello, {$PH}!',
        }));
      });
      tearDown(clearTranslations);

      test('should render template literals as-is', () {
        expect($localize(t(['abc'])), 'abc');
        expect($localize(t(['abc', '']), [1 + 2 + 3]), 'abc6');
        expect($localize(t(['abc', 'def']), [1 + 2 + 3]), 'abc6def');
        expect($localize(t(['abc', 'def', '']), [1 + 2 + 3, 4 + 5 + 6]), 'abc6def15');
        String getName() => 'World';
        expect($localize(t(['Hello, ', '!']), [getName()]), 'Hello, World!');
      });
    });

    group('to upper-case messageParts', () {
      setUp(() {
        loadTranslations(computeIds({
          'abc': 'ABC',
          r'abc{$PH}': r'ABC{$PH}',
          r'abc{$PH}def': r'ABC{$PH}DEF',
          r'abc{$PH}def{$PH_1}': r'ABC{$PH}DEF{$PH_1}',
          r'Hello, {$PH}!': r'HELLO, {$PH}!',
        }));
      });
      tearDown(clearTranslations);

      test('should render template literals with messages upper-cased', () {
        expect($localize(t(['abc'])), 'ABC');
        expect($localize(t(['abc', '']), [1 + 2 + 3]), 'ABC6');
        expect($localize(t(['abc', 'def']), [1 + 2 + 3]), 'ABC6DEF');
        expect($localize(t(['abc', 'def', '']), [1 + 2 + 3, 4 + 5 + 6]), 'ABC6DEF15');
        String getName() => 'World';
        expect($localize(t(['Hello, ', '!']), [getName()]), 'HELLO, World!');
      });
    });

    group('to reverse expressions', () {
      setUp(() {
        loadTranslations(computeIds({
          r'abc{$PH}def{$PH_1} - Hello, {$PH_2}!': r'abc{$PH_2}def{$PH_1} - Hello, {$PH}!',
        }));
      });
      tearDown(clearTranslations);

      test('should render template literals with expressions reversed', () {
        String getName() => 'World';
        expect(
          $localize(t(['abc', 'def', ' - Hello, ', '!']), [1 + 2 + 3, 4 + 5 + 6, getName()]),
          'abcWorlddef15 - Hello, 6!',
        );
      });
    });

    group('to remove expressions', () {
      setUp(() {
        loadTranslations(computeIds({
          r'abc{$PH}def{$PH_1} - Hello, {$PH_2}!': r'abc{$PH} - Hello, {$PH_2}!',
        }));
      });
      tearDown(clearTranslations);

      test('should render template literals with expressions removed', () {
        String getName() => 'World';
        expect(
          $localize(t(['abc', 'def', ' - Hello, ', '!']), [1 + 2 + 3, 4 + 5 + 6, getName()]),
          'abc6 - Hello, World!',
        );
      });
    });

    group('with a `__proto__` message id', () {
      tearDown(clearTranslations);

      test('should treat `__proto__` as an ordinary translation key', () {
        loadTranslations({
          '__proto__': 'pwned',
          computeMsgId('abc', ''): 'abc',
        });

        final store = $localize.TRANSLATIONS!;
        expect(store.containsKey('__proto__'), isTrue);
        expect(store['__proto__']!.text, 'pwned');
        // A translation loaded alongside it still resolves.
        expect($localize(t(['abc'])), 'abc');
      });
    });

    // ngx-specific: the runtime `translate` warns through `localizeWarn` and falls back to the
    // source message (TS: `console.warn`).
    group('missing translations', () {
      final warnings = <String>[];
      late void Function(String) previousWarn;
      setUp(() {
        previousWarn = localizeWarn;
        localizeWarn = warnings.add;
        loadTranslations({computeMsgId('abc', ''): 'ABC'});
      });
      tearDown(() {
        localizeWarn = previousWarn;
        warnings.clear();
        clearTranslations();
      });

      test('should warn and render the source message', () {
        expect($localize(t(['xyz'])), 'xyz');
        expect(warnings, ['No translation found for "${computeMsgId('xyz')}" ("xyz").']);
      });

      test('clearTranslations removes the translate function', () {
        clearTranslations();
        expect($localize.translate, isNull);
        expect($localize.TRANSLATIONS, isEmpty);
        expect($localize(t(['abc'])), 'abc');
      });
    });
  });
}
