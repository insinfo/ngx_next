import 'package:ngx_next/src/compiler/ngx/metadata.dart';
import 'package:test/test.dart';

void main() {
  test('unbounded and bounded parameters', () {
    expect(instantiateToBounds(null), isNull);
    expect(instantiateToBounds('<T>'), '<dynamic>');
    expect(instantiateToBounds('<T extends Object?>'), '<Object?>');
    expect(instantiateToBounds('<K, V extends num>'), '<dynamic, num>');
  });

  test('bounds referring to other parameters', () {
    expect(instantiateToBounds('<T, U extends Iterable<T>>'), '<dynamic, Iterable<dynamic>>');
    expect(instantiateToBounds('<U extends Map<K, T>, K extends String, T>'), '<Map<String, dynamic>, String, dynamic>');
    expect(instantiateToBounds('<T extends p.Base<T2>, T2>'), '<p.Base<dynamic>, dynamic>');
  });

  test('cycles become dynamic', () {
    expect(instantiateToBounds('<T extends Comparable<T>>'), '<Comparable<dynamic>>');
    expect(instantiateToBounds('<A extends List<B>, B extends List<A>>'), '<List<dynamic>, List<dynamic>>');
  });

  test('metadata, functions and records in bounds', () {
    expect(instantiateToBounds('<@Deprecated("x") T extends void Function(int, String)>'),
        '<void Function(int, String)>');
    expect(instantiateToBounds('<T extends (int, {String s}), U>'), '<(int, {String s}), dynamic>');
    expect(instantiateToBounds('<T, R extends T Function()>'), '<dynamic, dynamic Function()>');
  });

  test('a member named like a parameter is not substituted', () {
    expect(instantiateToBounds('<T, U extends p.T>'), '<dynamic, p.T>');
  });
}
