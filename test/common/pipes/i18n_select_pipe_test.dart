// Port of angular/packages/common/test/pipes/i18n_select_pipe_spec.ts.
import 'package:ngx_next/src/common/pipes/i18n_select_pipe.dart';
import 'package:test/test.dart';

void main() {
  group('I18nSelectPipe', () {
    const pipe = I18nSelectPipe();
    const mapping = <String, String>{'male': 'Invite him.', 'female': 'Invite her.', 'other': 'Invite them.'};

    group('transform', () {
      test('should return the "male" text if value is "male"', () {
        final val = pipe.transform('male', mapping);
        expect(val, 'Invite him.');
      });

      test('should return the "female" text if value is "female"', () {
        final val = pipe.transform('female', mapping);
        expect(val, 'Invite her.');
      });

      test('should return the "other" text if value is neither "male" nor "female"', () {
        expect(pipe.transform('Anything else', mapping), 'Invite them.');
      });

      test('should return an empty text if value is null or undefined', () {
        expect(pipe.transform(null, mapping), '');
        // `void 0` (undefined) maps to Dart null.
        expect(pipe.transform(null, mapping), '');
      });

      test('should throw on bad arguments', () {},
          skip: 'A non-map `mapping` (\'hey\') is rejected statically by Dart types '
              '(`Map<String, String> mapping`).');

      test('should work with null-prototype mappings (Object.create(null))', () {
        // Dart maps have no prototype chain: a plain map is the equivalent.
        final nullProtoMapping = <String, String>{'greeting': 'hello', 'other': 'fallback'};
        expect(pipe.transform('greeting', nullProtoMapping), 'hello');
      });

      test('should work when hasOwnProperty is shadowed by a mapping key', () {
        // The JS mapping holds a function under `hasOwnProperty`; a
        // `Map<String, String>` can only hold a string there.
        final shadowedMapping = <String, String>{'hasOwnProperty': 'false', 'greeting': 'hello'};
        expect(pipe.transform('greeting', shadowedMapping), 'hello');
      });

      // Pipe-level equivalent of the TestBed check (`{{ 'other' | i18nSelect:mapping }}`).
      test('should be available as a standalone pipe (pipe-level)', () {
        expect(pipe.transform('other', mapping), 'Invite them.');
      });
    });
  });
}
