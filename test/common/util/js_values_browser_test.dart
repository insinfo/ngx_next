// The values of JavaScript have the same Dart types with every compiler.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:ngx_next/runtime.dart' show typedValue;
import 'package:ngx_next/src/common/util/js_values.dart';
import 'package:test/test.dart';

void main() {
  test('integers are ints, at any depth', () {
    final value = dartOf({
      'page': 3,
      'list': [1, 1.5, 'a', null],
      'map': {'x': -2},
    }.jsify())! as Map<Object?, Object?>;
    expect(value['page'], isA<int>().having((v) => '$v', 'text', '3'));
    expect(value['list'], [isA<int>(), 1.5, 'a', null]);
    expect((value['map']! as Map)['x'], isA<int>());
  });

  test('other numbers are doubles', () {
    for (final number in [0.5, double.infinity, double.negativeInfinity]) {
      expect(dartOf(number.toJS), number);
    }
    expect(dartOf(double.nan.toJS), isNaN);
  });

  test('typed data is kept', () {
    expect(dartOf(Float64List.fromList([1, 2]).toJS), isA<Float64List>());
  });

  test('an integer is written to an input of type double', () {
    final double value = typedValue(dartOf(3.toJS));
    expect(value, 3.0);
    final double? nullable = typedValue(dartOf(null));
    expect(nullable, isNull);
    final int integer = typedValue(dartOf(3.toJS));
    expect(integer, 3);
  });
}
