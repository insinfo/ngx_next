// Ported from angular/packages/localize/src/utils/test/messages_spec.ts
import 'package:ngx_next/localize.dart';
import 'package:test/test.dart';

TemplateStringsArray t(List<String> cooked, [List<String>? raw]) =>
    makeTemplateObject(cooked, raw ?? cooked);

Matcher throwsStateErrorWith(String message) =>
    throwsA(isA<StateError>().having((e) => e.message, 'message', message));

void expectMetadata(
  MessageMetadata actual, {
  required String text,
  String? description,
  String? meaning,
  String? customId,
  List<String>? legacyIds,
}) {
  expect(actual.text, text);
  expect(actual.description, description);
  expect(actual.meaning, meaning);
  expect(actual.customId, customId);
  expect(actual.legacyIds, legacyIds);
}

void main() {
  group('messages utils', () {
    group('parseMessage', () {
      test('should use the custom id parsed from the metadata for the message id, if available', () {
        final message = parseMessage(
          t([':@@custom-message-id:a', ':one:b', ':two:c']),
          [1, 2],
        );
        expect(message.customId, 'custom-message-id');
        expect(message.id, message.customId);
      });

      test('should compute the translation key if no metadata', () {
        final message = parseMessage(t(['a', ':one:b', ':two:c']), [1, 2]);
        expect(message.id, '8865273085679272414');
      });

      test('should compute the translation key if no custom id in the metadata', () {
        final message = parseMessage(t([':description:a', ':one:b', ':two:c']), [1, 2]);
        expect(message.id, '8865273085679272414');
      });

      test('should compute a different id if the meaning changes', () {
        final message1 = parseMessage(t(['abc']), []);
        final message2 = parseMessage(t([':meaning1|:abc']), []);
        final message3 = parseMessage(t([':meaning2|:abc']), []);
        expect(message1.id, isNot(message2.id));
        expect(message2.id, isNot(message3.id));
        expect(message3.id, isNot(message1.id));
      });

      test('should capture legacy ids if available', () {
        final message1 = parseMessage(
          t([':\u241Flegacy-1\u241Flegacy-2\u241Flegacy-3:a', ':one:b', ':two:c']),
          [1, 2],
        );
        expect(message1.id, '8865273085679272414');
        expect(message1.legacyIds, ['legacy-1', 'legacy-2', 'legacy-3']);

        final message2 = parseMessage(
          t([':@@custom-message-id\u241Flegacy-message-id:a', ':one:b', ':two:c']),
          [1, 2],
        );
        expect(message2.id, 'custom-message-id');
        expect(message2.legacyIds, ['legacy-message-id']);

        final message3 = parseMessage(
          t([':@@custom-message-id:a', ':one:b', ':two:c']),
          [1, 2],
        );
        expect(message3.id, 'custom-message-id');
        expect(message3.legacyIds, <String>[]);
      });

      test('should infer placeholder names if not given', () {
        final parts1 = ['a', 'b', 'c'];
        final message1 = parseMessage(t(parts1, parts1), [1, 2]);
        expect(message1.id, '8107531564991075946');

        final parts2 = ['a', ':custom1:b', ':custom2:c'];
        final message2 = parseMessage(t(parts2, parts2), [1, 2]);
        expect(message2.id, '1822117095464505589');

        // Note that the placeholder names are part of the message so affect the message id.
        expect(message1.id, isNot(message2.id));
        expect(message1.text, isNot(message2.text));
      });

      test('should ignore placeholder blocks whose markers have been escaped', () {
        final message = parseMessage(
          t(['a', ':one:b', ':two:c'], ['a', '\\:one:b', '\\:two:c']),
          [1, 2],
        );
        expect(message.id, '2623373088949454037');
      });

      test('should extract the meaning, description and placeholder names', () {
        final message1 = parseMessage(t(['abc']), []);
        expect(message1.messageParts, ['abc']);
        expect(message1.meaning, '');
        expect(message1.description, '');
        expect(message1.placeholderNames, <String>[]);

        final message2 = parseMessage(t([':meaning|description:abc']), []);
        expect(message2.messageParts, ['abc']);
        expect(message2.meaning, 'meaning');
        expect(message2.description, 'description');
        expect(message2.placeholderNames, <String>[]);

        final message3 = parseMessage(t(['a', ':custom:b', 'c']), [0, 1]);
        expect(message3.messageParts, ['a', 'b', 'c']);
        expect(message3.meaning, '');
        expect(message3.description, '');
        expect(message3.placeholderNames, ['custom', 'PH_1']);
      });

      test('should build a map of named placeholders to expressions', () {
        final message = parseMessage(t(['a', ':one:b', ':two:c']), [1, 2]);
        expect(message.substitutions, {'one': 1, 'two': 2});
      });

      test('should build a map of implied placeholders to expressions', () {
        final message = parseMessage(t(['a', 'b', 'c']), [1, 2]);
        expect(message.substitutions, {'PH': 1, 'PH_1': 2});
      });
    });

    group('splitBlock()', () {
      test('should return just the text if there is no block', () {
        expect(splitBlock('abc def', 'abc def'), (text: 'abc def', block: null));
      });

      test('should return just the text and block if there is one', () {
        expect(
          splitBlock(':block info:abc def', ':block info:abc def'),
          (text: 'abc def', block: 'block info'),
        );
      });

      test('should handle an empty block if there is one', () {
        expect(splitBlock('::abc def', '::abc def'), (text: 'abc def', block: ''));
      });

      test('should error on an unterminated block', () {
        expect(
          () => splitBlock(':abc def', ':abc def'),
          throwsStateErrorWith('Unterminated \$localize metadata block in ":abc def".'),
        );
      });

      test('should handle escaped block markers', () {
        expect(
          splitBlock(':part of the message:abc def', '\\:part of the message:abc def'),
          (text: ':part of the message:abc def', block: null),
        );
        expect(
          splitBlock(
              ':block with escaped : in it:abc def', ':block with escaped \\: in it:abc def'),
          (text: 'abc def', block: 'block with escaped : in it'),
        );
      });
    });

    group('findEndOfBlock()', () {
      test('should throw error if there is no end of block marker', () {
        expect(
          () => findEndOfBlock(':some text', ':some text'),
          throwsStateErrorWith('Unterminated \$localize metadata block in ":some text".'),
        );
        expect(
          () => findEndOfBlock(':escaped colon:', ':escaped colon\\:'),
          throwsStateErrorWith(
              'Unterminated \$localize metadata block in ":escaped colon\\:".'),
        );
      });

      test('should return index of the end of block marker', () {
        expect(findEndOfBlock(':block:', ':block:'), 6);
        expect(findEndOfBlock(':block::', ':block::'), 6);
        expect(findEndOfBlock(':block:some text', ':block:some text'), 6);
        expect(findEndOfBlock(':block:some text:more text', ':block:some text:more text'), 6);
        expect(findEndOfBlock('::::', ':\\:\\::'), 3);
        expect(findEndOfBlock(':block::', ':block\\::'), 7);
        expect(findEndOfBlock(':block:more:some text', ':block\\:more:some text'), 11);
        expect(
          findEndOfBlock(
              ':block:more:and-more:some text', ':block\\:more\\:and-more:some text'),
          20,
        );
      });
    });

    group('parseMetadata()', () {
      test('should return just the text if there is no block', () {
        expectMetadata(parseMetadata('abc def', 'abc def'), text: 'abc def');
      });

      test('should extract the metadata if provided', () {
        expectMetadata(
          parseMetadata(':description:abc def', ':description:abc def'),
          text: 'abc def',
          description: 'description',
          legacyIds: [],
        );
        expectMetadata(
          parseMetadata(':meaning|:abc def', ':meaning|:abc def'),
          text: 'abc def',
          meaning: 'meaning',
          legacyIds: [],
        );
        expectMetadata(
          parseMetadata(':@@message-id:abc def', ':@@message-id:abc def'),
          text: 'abc def',
          customId: 'message-id',
          legacyIds: [],
        );
        expectMetadata(
          parseMetadata(':meaning|description:abc def', ':meaning|description:abc def'),
          text: 'abc def',
          description: 'description',
          meaning: 'meaning',
          legacyIds: [],
        );
        expectMetadata(
          parseMetadata(':description@@message-id:abc def', ':description@@message-id:abc def'),
          text: 'abc def',
          description: 'description',
          customId: 'message-id',
          legacyIds: [],
        );
        expectMetadata(
          parseMetadata(':meaning|@@message-id:abc def', ':meaning|@@message-id:abc def'),
          text: 'abc def',
          meaning: 'meaning',
          customId: 'message-id',
          legacyIds: [],
        );
        expectMetadata(
          parseMetadata(
            ':description@@message-id\u241Flegacy-1\u241Flegacy-2\u241Flegacy-3:abc def',
            ':description@@message-id\u241Flegacy-1\u241Flegacy-2\u241Flegacy-3:abc def',
          ),
          text: 'abc def',
          description: 'description',
          customId: 'message-id',
          legacyIds: ['legacy-1', 'legacy-2', 'legacy-3'],
        );
        expectMetadata(
          parseMetadata(
            ':meaning|@@message-id\u241Flegacy-message-id:abc def',
            ':meaning|@@message-id\u241Flegacy-message-id:abc def',
          ),
          text: 'abc def',
          meaning: 'meaning',
          customId: 'message-id',
          legacyIds: ['legacy-message-id'],
        );
        expectMetadata(
          parseMetadata(
              ':meaning|\u241Flegacy-message-id:abc def', ':meaning|\u241Flegacy-message-id:abc def'),
          text: 'abc def',
          meaning: 'meaning',
          legacyIds: ['legacy-message-id'],
        );
        expectMetadata(
          parseMetadata(':\u241Flegacy-message-id:abc def', ':\u241Flegacy-message-id:abc def'),
          text: 'abc def',
          legacyIds: ['legacy-message-id'],
        );
      });

      test('should handle an empty block if there is one', () {
        expectMetadata(parseMetadata('::abc def', '::abc def'), text: 'abc def', legacyIds: []);
      });

      test('should handle escaped block markers', () {
        expectMetadata(
          parseMetadata(':part of the message:abc def', '\\:part of the message:abc def'),
          text: ':part of the message:abc def',
        );
      });
    });
  });
}
