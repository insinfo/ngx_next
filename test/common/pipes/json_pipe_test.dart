// Port of angular/packages/common/test/pipes/json_pipe_spec.ts.
import 'dart:convert' show JsonEncoder;

import 'package:ngx_next/src/common/pipes/json_pipe.dart';
import 'package:test/test.dart';

void main() {
  group('JsonPipe', () {
    const regNewLine = '\n';
    late Map<String, Object?> inceptionObj;
    late String inceptionObjString;
    late JsonPipe pipe;

    // `String.prototype.replace` with a string pattern replaces the first
    // occurrence only.
    String normalize(String? obj) => obj!.replaceFirst(regNewLine, '');

    setUp(() {
      inceptionObj = {
        'dream': {
          'dream': {'dream': 'Limbo'},
        },
      };
      inceptionObjString = '{\n'
          '  "dream": {\n'
          '    "dream": {\n'
          '      "dream": "Limbo"\n'
          '    }\n'
          '  }\n'
          '}';

      pipe = const JsonPipe();
    });

    group('transform', () {
      test('should return JSON-formatted string', () {
        expect(pipe.transform(inceptionObj), inceptionObjString);
      });

      test('should return JSON-formatted string even when normalized', () {
        final dream1 = normalize(pipe.transform(inceptionObj));
        final dream2 = normalize(inceptionObjString);
        expect(dream1, dream2);
      });

      test('should return JSON-formatted string similar to Json.stringify', () {
        final dream1 = normalize(pipe.transform(inceptionObj));
        // `JSON.stringify(inceptionObj, null, 2)` counterpart.
        final dream2 = normalize(const JsonEncoder.withIndent('  ').convert(inceptionObj));
        expect(dream1, dream2);
      });
    });

    group('integration', () {
      // The spec renders `{{data | json}}` in an Eager component; the pipe is
      // impure, so the same behaviour is exercised directly: a mutated list
      // yields a new rendering on the next call.
      test('should work with mutable objects (pipe-level)', () {
        final mutable = <int>[1];
        expect(pipe.transform(mutable), '[\n  1\n]');

        mutable.add(2);
        expect(pipe.transform(mutable), '[\n  1,\n  2\n]');
      });
    });

    // Pipe-level equivalent of the TestBed check (`{{ {'a': 1} | json }}`).
    test('should be available as a standalone pipe (pipe-level)', () {
      final content = pipe.transform(<String, Object?>{'a': 1})!;
      expect(content.replaceAll(RegExp(r'\s'), ''), '{"a":1}');
    });
  });
}
