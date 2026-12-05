// Ported from angular/packages/localize/tools/test/extract/translation_files/format_options_spec.ts

// ignore_for_file: unused_import

import 'dart:convert';

import 'package:ngx_next/src/localize/messages.dart';
import 'package:ngx_next/src/localize/tools/extract/translation_files/icu_parsing.dart';
import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('format_options', () {
    describe('validateOptions()', () {
      it('should do nothing if there are no options', () {
        expect(
            () => validateOptions('TestSerializer', [
                  ('key', ['value1', 'value2'])
                ], {}),
            returnsNormally);
      });

      it('should do nothing if the options are valid', () {
        expect(
            () => validateOptions('TestSerializer', [
                  ('key', ['value1', 'value2'])
                ], {
                  'key': 'value1'
                }),
            returnsNormally);
      });

      it('should error if there is an unexpected option', () {
        expect(
            () => validateOptions('TestSerializer', [
                  ('key', ['value1', 'value2'])
                ], {
                  'wrong': 'xxx'
                }),
            throwsA(errorWithMessage(
                'Invalid format option for TestSerializer: "wrong".\n' +
                    'Allowed options are ["key"].')));
      });

      it('should error if there is an unexpected option value', () {
        expect(
            () => validateOptions('TestSerializer', [
                  ('key', ['value1', 'value2'])
                ], {
                  'key': 'other'
                }),
            throwsA(errorWithMessage(
                'Invalid format option value for TestSerializer: "key".\n' +
                    'Allowed option values are ["value1","value2"] but received "other".')));
      });
    });

    describe('parseFormatOptions()', () {
      it('should parse the string as JSON', () {
        expect(parseFormatOptions('{"a": "1", "b": "2"}'),
            equals({'a': '1', 'b': '2'}));
      });

      it('should parse undefined into an empty object', () {
        expect(parseFormatOptions(null), equals({}));
      });
    });
  });
}
