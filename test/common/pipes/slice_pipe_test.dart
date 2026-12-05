// Port of angular/packages/common/test/pipes/slice_pipe_spec.ts.
import 'package:ngx_next/src/common/pipes/slice_pipe.dart';
import 'package:test/test.dart';

void main() {
  group('SlicePipe', () {
    late List<int> list;
    late String str;
    late SlicePipe pipe;

    setUp(() {
      list = [1, 2, 3, 4, 5];
      str = 'tuvwxyz';
      pipe = const SlicePipe();
    });

    group('supports', () {
      test('should support strings', () {
        expect(() => pipe.transform(str, 0), returnsNormally);
      });
      test('should support lists', () {
        expect(() => pipe.transform(list, 0), returnsNormally);
      });
      test('should support readonly lists', () {
        expect(() => pipe.transform(List<int>.unmodifiable(list), 0), returnsNormally);
      });

      test('should not support other objects', () {
        expect(() => pipe.transform(<String, Object?>{}, 0), throwsA(anything));
      });
    });

    group('transform', () {
      test('should return null if the value is null', () {
        expect(pipe.transform<List<int>>(null, 1), isNull);
      });

      test('should return null if the value is undefined', () {
        // JS `undefined` maps to Dart null.
        expect(pipe.transform<String>(null, 1), isNull);
      });

      test('should return all items after START index when START is positive and END is omitted', () {
        expect(pipe.transform(list, 3), [4, 5]);
        expect(pipe.transform(str, 3), 'wxyz');
      });

      test('should return last START items when START is negative and END is omitted', () {
        expect(pipe.transform(list, -3), [3, 4, 5]);
        expect(pipe.transform(str, -3), 'xyz');
      });

      test('should return all items between START and END index when START and END are positive', () {
        expect(pipe.transform(list, 1, 3), [2, 3]);
        expect(pipe.transform(str, 1, 3), 'uv');
      });

      test('should return all items between START and END from the end when START and END are negative', () {
        expect(pipe.transform(list, -4, -2), [2, 3]);
        expect(pipe.transform(str, -4, -2), 'wx');
      });

      test('should return an empty value if START is greater than END', () {
        expect(pipe.transform(list, 4, 2), <int>[]);
        expect(pipe.transform(str, 4, 2), '');
      });

      test('should return an empty value if START greater than input length', () {
        expect(pipe.transform(list, 99), <int>[]);
        expect(pipe.transform(str, 99), '');
      });

      test('should return entire input if START is negative and greater than input length', () {
        expect(pipe.transform(list, -99), [1, 2, 3, 4, 5]);
        expect(pipe.transform(str, -99), 'tuvwxyz');
      });

      test('should not modify the input list', () {
        expect(pipe.transform(list, 2), [3, 4, 5]);
        expect(list, [1, 2, 3, 4, 5]);
      });
    });

    group('integration', () {
      // The spec renders `{{(data | slice:1).join(",") }}` in an Eager
      // component; the pipe is impure, so the same behaviour is exercised
      // directly: a mutated list yields a new slice on the next call.
      test('should work with mutable arrays (pipe-level)', () {
        final mutable = <int>[1, 2];
        expect(pipe.transform(mutable, 1)!.join(','), '2');

        mutable.add(3);
        expect(pipe.transform(mutable, 1)!.join(','), '2,3');
      });
    });

    // Pipe-level equivalent of the TestBed check (`{{ title | slice:0:5 }}`).
    test('should be available as a standalone pipe (pipe-level)', () {
      expect(pipe.transform('Hello World!', 0, 5), 'Hello');
    });
  });
}
