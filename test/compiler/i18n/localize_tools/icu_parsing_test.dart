// Ported from angular/packages/localize/tools/test/extract/translation_files/icu_parsing_spec.ts

// ignore_for_file: unused_import

import 'dart:convert';

import 'package:ngx_next/src/localize/messages.dart';
import 'package:ngx_next/src/localize/tools/extract/translation_files/icu_parsing.dart';
import 'package:ngx_next/src/localize/tools/tools.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  describe('extractIcuPlaceholders()', () {
    it('should return a single string if there is no ICU', () {
      expect(extractIcuPlaceholders(''), equals(['']));
      expect(extractIcuPlaceholders('some text'), equals(['some text']));
      expect(extractIcuPlaceholders('some } text'), equals(['some } text']));
      expect(extractIcuPlaceholders('this is {not an ICU}'),
          equals(['this is {not an ICU}']));
    });

    it('should return a single string if there are no ICU placeholders', () {
      expect(
          extractIcuPlaceholders(
              '{VAR_PLURAL, plural, one {SOME} few {FEW} other {OTHER}}'),
          equals(['{VAR_PLURAL, plural, one {SOME} few {FEW} other {OTHER}}']));
      expect(
          extractIcuPlaceholders(
              '{VAR_SELECT, select, male {HE} female {SHE} other {XE}}'),
          equals(['{VAR_SELECT, select, male {HE} female {SHE} other {XE}}']));
    });

    it('should split out simple interpolation placeholders', () {
      expect(
          extractIcuPlaceholders(
            '{VAR_PLURAL, plural, one {{INTERPOLATION}} few {pre {INTERPOLATION_1}} other {{INTERPOLATION_2} post}}',
          ),
          equals([
            '{VAR_PLURAL, plural, one {',
            'INTERPOLATION',
            '} few {pre ',
            'INTERPOLATION_1',
            '} other {',
            'INTERPOLATION_2',
            ' post}}',
          ]));
    });

    it('should split out element placeholders', () {
      expect(
          extractIcuPlaceholders(
            '{VAR_PLURAL, plural, one {{START_BOLD_TEXT}something bold{CLOSE_BOLD_TEXT}} other {pre {START_TAG_SPAN}middle{CLOSE_TAG_SPAN} post}}',
          ),
          equals([
            '{VAR_PLURAL, plural, one {',
            'START_BOLD_TEXT',
            'something bold',
            'CLOSE_BOLD_TEXT',
            '} other {pre ',
            'START_TAG_SPAN',
            'middle',
            'CLOSE_TAG_SPAN',
            ' post}}',
          ]));
    });

    it('should handle nested ICUs', () {
      expect(
          extractIcuPlaceholders(
            [
              '{VAR_SELECT_1, select,',
              '  invoice {Invoice for {INTERPOLATION}}',
              '  payment {{VAR_SELECT, select,',
              '    processor {Payment gateway}',
              '    other {{INTERPOLATION_1}}',
              '  }}',
              '}',
            ].join('\n'),
          ),
          equals([
            '{VAR_SELECT_1, select,\n  invoice {Invoice for ',
            'INTERPOLATION',
            '}\n  payment {{VAR_SELECT, select,\n    processor {Payment gateway}\n    other {',
            'INTERPOLATION_1',
            '}\n  }}\n}',
          ]));
    });
  });
}
