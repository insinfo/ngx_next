// Port of angular/packages/common/test/pipes/keyvalue_pipe_spec.ts.
//
// JS objects and JS Maps both map to Dart maps: object keys are strings
// (`{1: 2}` -> `{'1': 2}`), Map keys keep their type.
import 'package:ngx_next/src/common/differs/keyvalue_differs.dart';
import 'package:ngx_next/src/common/pipes/json_pipe.dart';
import 'package:ngx_next/src/common/pipes/keyvalue_pipe.dart';
import 'package:test/test.dart';

KeyValuePipe _newPipe() => KeyValuePipe.withDiffers(defaultKeyValueDiffersFactory());

/// Plain `{key, value}` records so `equals` performs `toEqual`-like deep
/// equality (including map keys).
List<Map<String, Object?>>? _kv<K, V>(List<KeyValue<K, V>>? list) =>
    list?.map((e) => <String, Object?>{'key': e.key, 'value': e.value}).toList();

Map<String, Object?> _e(Object? key, Object? value) => {'key': key, 'value': value};

void main() {
  group('KeyValuePipe', () {
    test('should return null when given null', () {
      final pipe = _newPipe();
      expect(pipe.transform<Object?, Object?>(null), isNull);
    });
    test('should return null when given undefined', () {
      // JS `undefined` maps to Dart null.
      final pipe = _newPipe();
      expect(pipe.transform<Object?, Object?>(null), isNull);
    });
    test('should return null for an unsupported type', () {},
        skip: 'A function is rejected statically by Dart types (`Map<K, V>? input`).');

    group('object dictionary', () {
      test('should return empty array of an empty dictionary', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<String, Object?>{})), isEmpty);
      });
      test('should transform a basic dictionary', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<String, int>{'1': 2})), [_e('1', 2)]);
      });
      test('should order by alpha', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<String, int>{'b': 1, 'a': 1})), [_e('a', 1), _e('b', 1)]);
      });
      test('should order by numerical', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<String, int>{'2': 1, '1': 1})), [_e('1', 1), _e('2', 1)]);
      });
      test('should order by numerical and alpha', () {
        final pipe = _newPipe();
        final input = <String, int>{'2': 1, '1': 1, 'b': 1, '0': 1, '3': 1, 'a': 1};
        expect(_kv(pipe.transform(input)), [
          _e('0', 1),
          _e('1', 1),
          _e('2', 1),
          _e('3', 1),
          _e('a', 1),
          _e('b', 1),
        ]);
      });
      test('should not order by alpha when compareFn is null', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<String, int>{'b': 1, 'a': 1}, null)), [_e('b', 1), _e('a', 1)]);
      });
      test('should reorder when compareFn changes', () {
        final pipe = _newPipe();
        final input = <String, int>{'b': 1, 'a': 2};
        pipe.transform<String, int>(input);
        expect(_kv(pipe.transform<String, int>(input, (a, b) => a.value - b.value)), [_e('b', 1), _e('a', 2)]);
      });
      test('should restore natural order when compareFn changes to null', () {
        final pipe = _newPipe();
        final input = <String, int>{'b': 1, 'a': 2};
        expect(_kv(pipe.transform<String, int>(input)), [_e('a', 2), _e('b', 1)]);
        expect(_kv(pipe.transform<String, int>(input, null)), [_e('b', 1), _e('a', 2)]);
      });
      test('should return the same ref if nothing changes', () {
        final pipe = _newPipe();
        final transform1 = pipe.transform(<String, int>{'1': 2});
        final transform2 = pipe.transform(<String, int>{'1': 2});
        expect(identical(transform1, transform2), true);
      });
      test('should return a new ref if something changes', () {
        final pipe = _newPipe();
        final transform1 = pipe.transform(<String, int>{'1': 2});
        final transform2 = pipe.transform(<String, int>{'1': 3});
        expect(!identical(transform1, transform2), true);
      });
      test('should accept a type union of an object with string keys and null', () {
        Map<String, String>? value;
        final pipe = _newPipe();
        expect(pipe.transform(value), isNull);
      });
      test('should accept a type union of an object with number keys and null', () {
        // `{[key: number]: string}`: JS object keys are strings at runtime.
        Map<String, String>? value;
        final pipe = _newPipe();
        expect(pipe.transform(value), isNull);
      });

      test('should preserve a literal key union instead of widening it to string', () {
        // The compile-time part (literal key union) has no Dart equivalent;
        // the runtime assertions are ported.
        final pipe = _newPipe();
        final input = <String, int>{'a': 1, 'b': 2};
        final result = pipe.transform(input)!;

        final String key = result[0].key;

        expect(key, 'a');
        expect(_kv(result), [_e('a', 1), _e('b', 2)]);
      });

      test('should still collapse a numerically-keyed object to string keys', () {
        final pipe = _newPipe();
        final input = <String, String>{'1': 'one', '2': 'two'};
        final result = pipe.transform(input)!;

        final String key = result[0].key;

        expect(key, '1');
        expect(_kv(result), [_e('1', 'one'), _e('2', 'two')]);
      });

      test('should accept an object with optional keys', () {
        // `Partial<MyInterface>` with `three: undefined` (an own property).
        final myData = <String, Object?>{'one': 'One', 'two': 2, 'three': null};

        final pipe = _newPipe();
        expect(pipe.transform(myData)?.length, 3);

        int differ(KeyValue<String, Object?> a, KeyValue<String, Object?> b) => 1;
        expect(pipe.transform(myData, differ)?.length, 3);
      });

      test('should accept an nullable object with optional keys (null)', () {
        Map<String, String>? value;
        final pipe = _newPipe();
        expect(pipe.transform(value), isNull);
      });

      test('should accept an nullable object with optional keys (non-null)', () {
        final Map<String, String>? value = {};
        final pipe = _newPipe();
        expect(pipe.transform(value)?.length, 0);

        final Map<String, String>? value2 = {'one': '1', 'three': '3'};
        final kv = pipe.transform(value2);
        expect(kv?.length, 2);
        expect(_kv(kv), contains(equals(_e('one', '1'))));
        expect(_kv(kv), contains(equals(_e('three', '3'))));
      });
    });

    group('Map', () {
      test('should return an empty array for an empty Map', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<Object?, Object?>{})), isEmpty);
      });
      test('should transform a basic Map', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<int, int>{1: 2})), [_e(1, 2)]);
      });
      test('should order by alpha', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<String, int>{'b': 1, 'a': 1})), [_e('a', 1), _e('b', 1)]);
      });
      test('should order by numerical', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<int, int>{2: 1, 1: 1})), [_e(1, 1), _e(2, 1)]);
      });
      test('should order by numerical and alpha', () {
        final pipe = _newPipe();
        final input = <Object, int>{2: 1, 1: 1, 'b': 1, 0: 1, 3: 1, 'a': 1};
        expect(_kv(pipe.transform(input)), [
          _e(0, 1),
          _e(1, 1),
          _e(2, 1),
          _e(3, 1),
          _e('a', 1),
          _e('b', 1),
        ]);
      });
      test('should order by complex types with compareFn', () {
        final pipe = _newPipe();
        final input = <Map<String, int>, int>{
          {'id': 1}: 1,
          {'id': 0}: 1,
        };
        expect(
          _kv(pipe.transform<Map<String, int>, int>(input, (a, b) => (a.key['id']! > b.key['id']! ? 1 : -1))),
          [
            _e({'id': 0}, 1),
            _e({'id': 1}, 1),
          ],
        );
      });
      test('should not order by alpha when compareFn is null', () {
        final pipe = _newPipe();
        expect(_kv(pipe.transform(<String, int>{'b': 1, 'a': 1}, null)), [_e('b', 1), _e('a', 1)]);
      });
      test('should reorder when compareFn changes', () {
        final pipe = _newPipe();
        final input = <String, int>{'b': 1, 'a': 2};
        pipe.transform<String, int>(input);
        expect(_kv(pipe.transform<String, int>(input, (a, b) => a.value - b.value)), [_e('b', 1), _e('a', 2)]);
      });
      test('should restore natural order when compareFn changes to null', () {
        final pipe = _newPipe();
        final input = <String, int>{'b': 1, 'a': 2};
        expect(_kv(pipe.transform<String, int>(input)), [_e('a', 2), _e('b', 1)]);
        expect(_kv(pipe.transform<String, int>(input, null)), [_e('b', 1), _e('a', 2)]);
      });
      test('should return the same ref if nothing changes', () {
        final pipe = _newPipe();
        final transform1 = pipe.transform(<int, int>{1: 2});
        final transform2 = pipe.transform(<int, int>{1: 2});
        expect(identical(transform1, transform2), true);
      });
      test('should return a new ref if something changes', () {
        final pipe = _newPipe();
        final transform1 = pipe.transform(<int, int>{1: 2});
        final transform2 = pipe.transform(<int, int>{1: 3});
        expect(!identical(transform1, transform2), true);
      });
      test('should accept a type union of a Map and null', () {
        Map<int, int>? value;
        final pipe = _newPipe();
        expect(pipe.transform(value), isNull);
      });
    });

    // Pipe-level equivalent of the TestBed check (`{{ value | keyvalue | json }}`):
    // the KeyValue records are handed to the JsonPipe as-is, as the template does.
    test('should be available as a standalone pipe (pipe-level)', () {
      final pipe = _newPipe();
      final kv = pipe.transform(<String, int>{'b': 1, 'a': 2});
      final content = const JsonPipe().transform(kv)!;
      expect(content.replaceAll(RegExp(r'\s'), ''), '[{"key":"a","value":2},{"key":"b","value":1}]');
    });
  });

  group('defaultComparator', () {
    // JS `Array.prototype.sort` is stable; `List.sort` is not guaranteed to
    // be, but for these tiny lists the VM uses insertion sort. The sort is
    // done on a copy so the "same order" assertion is meaningful.
    List<Map<String, Object?>> sorted(List<KeyValue<Object?, Object?>> values) =>
        _kv([...values]..sort(defaultComparator))!;

    test('should remain the same order when keys are equal', () {
      const key = 1;
      final values = <KeyValue<Object?, Object?>>[const KeyValue(key, 2), const KeyValue(key, 1)];
      expect(sorted(values), _kv(values));
    });
    test('should sort undefined keys to the end', () {
      // JS `undefined` maps to Dart null.
      final values = <KeyValue<Object?, Object?>>[const KeyValue(3, 1), const KeyValue(null, 3), const KeyValue(1, 2)];
      expect(sorted(values), [_e(1, 2), _e(3, 1), _e(null, 3)]);
    });
    test('should sort null keys to the end', () {
      final values = <KeyValue<Object?, Object?>>[const KeyValue(3, 1), const KeyValue(null, 3), const KeyValue(1, 2)];
      expect(sorted(values), [_e(1, 2), _e(3, 1), _e(null, 3)]);
    });
    test('should sort strings in alpha ascending', () {
      final values = <KeyValue<Object?, Object?>>[const KeyValue('b', 1), const KeyValue('a', 3)];
      expect(sorted(values), [_e('a', 3), _e('b', 1)]);
    });
    test('should sort numbers in numerical ascending', () {
      final values = <KeyValue<Object?, Object?>>[const KeyValue(2, 1), const KeyValue(1, 3)];
      expect(sorted(values), [_e(1, 3), _e(2, 1)]);
    });
    test('should sort boolean in false (0) -> true (1)', () {
      final values = <KeyValue<Object?, Object?>>[const KeyValue(true, 3), const KeyValue(false, 1)];
      expect(sorted(values), [_e(false, 1), _e(true, 3)]);
    });
    test('should sort numbers as strings in numerical ascending', () {
      final values = <KeyValue<Object?, Object?>>[const KeyValue('2', 1), const KeyValue(1, 3)];
      expect(sorted(values), [_e(1, 3), _e('2', 1)]);
    });
  });
}
