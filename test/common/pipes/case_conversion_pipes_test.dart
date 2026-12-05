// Port of angular/packages/common/test/pipes/case_conversion_pipes_spec.ts.
import 'package:ngx_next/src/common/pipes/case_conversion_pipes.dart';
import 'package:test/test.dart';

const String _typedSkip = 'Non-string input is rejected statically by Dart types '
    '(`String? transform(String? value)`), so the JS runtime throw cannot be reproduced.';

void main() {
  group('LowerCasePipe', () {
    late LowerCasePipe pipe;

    setUp(() {
      pipe = const LowerCasePipe();
    });

    test('should return lowercase', () {
      expect(pipe.transform('FOO'), 'foo');
    });

    test('should lowercase when there is a new value', () {
      expect(pipe.transform('FOO'), 'foo');
      expect(pipe.transform('BAr'), 'bar');
    });

    test('should map null to null', () {
      expect(pipe.transform(null), isNull);
    });
    test('should map undefined to null', () {
      // JS `undefined` maps to Dart null.
      expect(pipe.transform(null), isNull);
    });

    test('should not support numbers', () {}, skip: _typedSkip);
    test('should not support other objects', () {}, skip: _typedSkip);

    // Pipe-level equivalent of the TestBed check (`{{ 'FOO' | lowercase }}`).
    test('should be available as a standalone pipe (pipe-level)', () {
      expect(pipe.transform('FOO'), 'foo');
    });
  });

  group('TitleCasePipe', () {
    late TitleCasePipe pipe;

    setUp(() {
      pipe = const TitleCasePipe();
    });

    test('should return titlecase', () {
      expect(pipe.transform('foo'), 'Foo');
    });

    test('should return titlecase for subsequent words', () {
      expect(pipe.transform('one TWO Three fouR'), 'One Two Three Four');
    });

    test('should support empty strings', () {
      expect(pipe.transform(''), '');
    });

    test('should persist whitespace', () {
      expect(pipe.transform('one   two'), 'One   Two');
    });

    test('should titlecase when there is a new value', () {
      expect(pipe.transform('bar'), 'Bar');
      expect(pipe.transform('foo'), 'Foo');
    });

    test('should not capitalize letter after the quotes', () {
      expect(pipe.transform("it's complicated"), "It's Complicated");
    });

    test('should not treat non-space character as a separator', () {
      expect(pipe.transform('one,two,three'), 'One,two,three');
      expect(pipe.transform('true|false'), 'True|false');
      expect(pipe.transform('foo-vs-bar'), 'Foo-vs-bar');
    });

    test('should support support all whitespace characters', () {
      expect(pipe.transform('one\ttwo'), 'One\tTwo');
      expect(pipe.transform('three\rfour'), 'Three\rFour');
      expect(pipe.transform('five\nsix'), 'Five\nSix');
    });

    test('should work properly for non-latin alphabet', () {
      expect(pipe.transform('føderation'), 'Føderation');
      expect(pipe.transform('poniedziałek'), 'Poniedziałek');
      expect(pipe.transform('éric'), 'Éric');
    });

    test('should handle numbers at the beginning of words', () {
      expect(pipe.transform('frodo was 1st and bilbo was 2nd'), 'Frodo Was 1st And Bilbo Was 2nd');
      expect(pipe.transform('1ST'), '1st');
    });

    test('should map null to null', () {
      expect(pipe.transform(null), isNull);
    });

    test('should map undefined to null', () {
      // JS `undefined` maps to Dart null.
      expect(pipe.transform(null), isNull);
    });

    test('should not support numbers', () {}, skip: _typedSkip);
    test('should not support other objects', () {}, skip: _typedSkip);

    // Pipe-level equivalent of the TestBed check (`{{ 'foo' | titlecase }}`).
    test('should be available as a standalone pipe (pipe-level)', () {
      expect(pipe.transform('foo'), 'Foo');
    });
  });

  group('UpperCasePipe', () {
    late UpperCasePipe pipe;

    setUp(() {
      pipe = const UpperCasePipe();
    });

    test('should return uppercase', () {
      expect(pipe.transform('foo'), 'FOO');
    });

    test('should uppercase when there is a new value', () {
      expect(pipe.transform('foo'), 'FOO');
      expect(pipe.transform('bar'), 'BAR');
    });

    test('should map null to null', () {
      expect(pipe.transform(null), isNull);
    });
    test('should map undefined to null', () {
      // JS `undefined` maps to Dart null.
      expect(pipe.transform(null), isNull);
    });

    test('should not support numbers', () {}, skip: _typedSkip);
    test('should not support other objects', () {}, skip: _typedSkip);

    // Pipe-level equivalent of the TestBed check (`{{ 'foo' | uppercase }}`).
    test('should be available as a standalone pipe (pipe-level)', () {
      expect(pipe.transform('foo'), 'FOO');
    });
  });
}
