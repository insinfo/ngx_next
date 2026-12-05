// Ported from angular/packages/localize/tools/test/extract/translation_files/json_translation_serializer_spec.ts

// ignore_for_file: unused_import

import 'dart:convert';

import 'package:ngx_next/src/localize/messages.dart';
import 'package:ngx_next/src/localize/tools/extract/translation_files/icu_parsing.dart';
import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('JsonTranslationSerializer', () {
    describe('renderFile()', () {
      it('should convert a set of parsed messages into a JSON string', () {
        final messages = [
          mockMessage('12345', ['a', 'b', 'c'], ['PH', 'PH_1'],
              meaning: 'some meaning'),
          mockMessage('54321', ['a', 'b', 'c'], ['PH', 'PH_1'],
              customId: 'someId'),
          mockMessage(
              '67890', ['a', '', 'c'], ['START_TAG_SPAN', 'CLOSE_TAG_SPAN'],
              description: 'some description'),
          mockMessage(
              '13579', ['', 'b', ''], ['START_BOLD_TEXT', 'CLOSE_BOLD_TEXT']),
          mockMessage('24680', ['a'], [],
              meaning: 'meaning', description: 'and description'),
          mockMessage('80808', ['multi\nlines'], []),
          mockMessage('90000', ['<escape', 'me>'], ['double-quotes-"']),
          mockMessage('100000', [
            'pre-ICU {VAR_SELECT, select, a {a} b {{INTERPOLATION}} c {pre {INTERPOLATION_1} post}} post-ICU',
          ], []),
          mockMessage('100001', [
            '{VAR_PLURAL, plural, one {{START_BOLD_TEXT}something bold{CLOSE_BOLD_TEXT}} other {pre {START_TAG_SPAN}middle{CLOSE_TAG_SPAN} post}}',
          ], []),
        ];
        final serializer = SimpleJsonTranslationSerializer('xx');
        final output = serializer.serialize(messages);
        expect(
            output,
            equals([
              '{',
              '  "locale": "xx",',
              '  "translations": {',
              '    "12345": "a{\$PH}b{\$PH_1}c",',
              '    "13579": "{\$START_BOLD_TEXT}b{\$CLOSE_BOLD_TEXT}",',
              '    "24680": "a",',
              '    "67890": "a{\$START_TAG_SPAN}{\$CLOSE_TAG_SPAN}c",',
              '    "80808": "multi\\nlines",',
              '    "90000": "<escape{\$double-quotes-\\"}me>",',
              '    "100000": "pre-ICU {VAR_SELECT, select, a {a} b {{INTERPOLATION}} c {pre {INTERPOLATION_1} post}} post-ICU",',
              '    "100001": "{VAR_PLURAL, plural, one {{START_BOLD_TEXT}something bold{CLOSE_BOLD_TEXT}} other {pre {START_TAG_SPAN}middle{CLOSE_TAG_SPAN} post}}",',
              '    "someId": "a{\$PH}b{\$PH_1}c"',
              '  }',
              '}',
            ].join('\n')));
      });
    });
  });
}
