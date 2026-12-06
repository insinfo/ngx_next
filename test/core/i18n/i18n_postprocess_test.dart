// Ported from angular/packages/core/test/render3/i18n/i18n_spec.ts (`i18nPostprocess`) and the
// sub-template extraction of i18n_parse.ts (`getTranslationForTemplate`).
import 'package:ngx_next/src/core/i18n/i18n.dart' show getTranslationForTemplate;
import 'package:ngx_next/src/core/i18n/i18n_postprocess.dart';
import 'package:test/test.dart';

/// Markers are written with `_` and converted to U+FFFD (underscores between two letters or digits,
/// as in `VAR_PLURAL`, are kept).
String m(String s) => s.replaceAll(RegExp(r'(?<![A-Z0-9])_|_(?![A-Z0-9])'), String.fromCharCode(0xFFFD));

void main() {
  group('i18nPostprocess', () {
    test('should handle valid cases', () {
      final arr = [m('_*1:1__#2:1_'), m('_#4:1_'), m('_6:1_'), m('_/#2:1__/*1:1_')];
      final str = '[${arr.join('|')}]';
      final cases = <(String, Map<String, Object>, String)>[
        // empty string
        ('', {}, ''),
        // string without any special cases
        ('Foo [1,2,3] Bar - no ICU here', {}, 'Foo [1,2,3] Bar - no ICU here'),
        // multi-value cases
        (
          'Start: $str, $str and $str, $str end.',
          {},
          'Start: ${arr[0]}, ${arr[1]} and ${arr[2]}, ${arr[3]} end.',
        ),
        // replace VAR_SELECT
        (
          'My ICU: {VAR_SELECT, select, =1 {one} other {other}}',
          {'VAR_SELECT': m('_1:2_')},
          m('My ICU: {_1:2_, select, =1 {one} other {other}}'),
        ),
        (
          'My ICU: {\n\n\tVAR_SELECT_1 \n\n, select, =1 {one} other {other}}',
          {'VAR_SELECT_1': m('_1:2_')},
          m('My ICU: {\n\n\t_1:2_ \n\n, select, =1 {one} other {other}}'),
        ),
        // replace VAR_PLURAL
        (
          'My ICU: {VAR_PLURAL, plural, one {1} other {other}}',
          {'VAR_PLURAL': m('_1:2_')},
          m('My ICU: {_1:2_, plural, one {1} other {other}}'),
        ),
        // do not replace VAR_* anywhere else in a string (only in ICU)
        (
          'My ICU: {VAR_PLURAL, plural, one {1} other {other}} VAR_PLURAL and VAR_SELECT',
          {'VAR_PLURAL': m('_1:2_')},
          m('My ICU: {_1:2_, plural, one {1} other {other}} VAR_PLURAL and VAR_SELECT'),
        ),
        // replace VAR_*'s in nested ICUs
        (
          'My ICU: {VAR_PLURAL, plural, one {1 - {VAR_SELECT, age, 50 {fifty} other {other}}} other {other}}',
          {'VAR_PLURAL': m('_1:2_'), 'VAR_SELECT': m('_5_')},
          m('My ICU: {_1:2_, plural, one {1 - {_5_, age, 50 {fifty} other {other}}} other {other}}'),
        ),
        (
          'My ICU: {VAR_PLURAL, plural, one {1 - {VAR_PLURAL_1, age, 50 {fifty} other {other}}} other {other}}',
          {'VAR_PLURAL': m('_1:2_'), 'VAR_PLURAL_1': m('_5_')},
          m('My ICU: {_1:2_, plural, one {1 - {_5_, age, 50 {fifty} other {other}}} other {other}}'),
        ),
        // ICU replacement
        (
          m('My ICU #1: _I18N_EXP_ICU_, My ICU #2: _I18N_EXP_ICU_'),
          {
            'ICU': ['ICU_VALUE_1', 'ICU_VALUE_2'],
          },
          'My ICU #1: ICU_VALUE_1, My ICU #2: ICU_VALUE_2',
        ),
        // mixed case
        (
          m('Start: $str, $str. ICU: {VAR_SELECT, count, 10 {ten} other {other}}. Another ICU: '
              '_I18N_EXP_ICU_ and $str, $str and one more ICU: _I18N_EXP_ICU_ and end.'),
          {
            'VAR_SELECT': m('_1:2_'),
            'ICU': ['ICU_VALUE_1', 'ICU_VALUE_2'],
          },
          m('Start: ${arr[0]}, ${arr[1]}. ICU: {_1:2_, count, 10 {ten} other {other}}. Another ICU: '
              'ICU_VALUE_1 and ${arr[2]}, ${arr[3]} and one more ICU: ICU_VALUE_2 and end.'),
        ),
      ];
      for (final (input, replacements, output) in cases) {
        expect(i18nPostprocess(input, replacements), output, reason: input);
      }
    });

    test('should handle placeholders in ICUs', () {
      expect(
        i18nPostprocess('{VAR_PLURAL, plural, one {{START_BOLD}1{END_BOLD}} other {many}}',
            <String, Object>{'VAR_PLURAL': m('_1_'), 'START_BOLD': '<b>', 'END_BOLD': '</b>'}),
        m('{_1_, plural, one {<b>1</b>} other {many}}'),
      );
    });

    test('should throw in case we have invalid string', () {
      expect(
        () => i18nPostprocess(m('My ICU #1: _I18N_EXP_ICU_, My ICU #2: _I18N_EXP_ICU_'), <String, Object>{
          'ICU': ['ICU_VALUE_1'],
        }),
        throwsStateError,
      );
    });
  });

  group('getTranslationForTemplate', () {
    test('extracts the root template and nested templates', () {
      final message = m('_#1_-Start-_*2:1_-Inner _1:1__/*2:1_ End_/#1_');
      expect(getTranslationForTemplate(message, 0), m('_#1_-Start-_*2:1__/*2:1_ End_/#1_'));
      expect(getTranslationForTemplate(message, 1), m('-Inner _1:1_'));
    });

    test('nested sub-templates are removed from their parent', () {
      final message = m('a_*1:1_b_*2:2_c_/*2:2_d_/*1:1_e');
      expect(getTranslationForTemplate(message, 0), m('a_*1:1__/*1:1_e'));
      expect(getTranslationForTemplate(message, 1), m('b_*2:2__/*2:2_d'));
      expect(getTranslationForTemplate(message, 2), 'c');
    });
  });
}
