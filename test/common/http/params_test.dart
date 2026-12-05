// Port of angular/packages/common/http/test/params_spec.ts.
import 'package:ngx_next/http.dart';
import 'package:test/test.dart';

void main() {
  group('initialization', () {
    test('is empty at construction', () => expect(HttpParams().toString(), ''));

    test('parses an existing url', () {
      final body = HttpParams(fromString: 'a=b&c=d&c=e');
      expect(body.getAll('a'), ['b']);
      expect(body.getAll('c'), ['d', 'e']);
    });

    test('ignores a question mark in a url', () {
      final body = HttpParams(fromString: '?a=b&c=d&c=e');
      expect(body.getAll('a'), ['b']);
      expect(body.getAll('c'), ['d', 'e']);
    });

    test('only removes the question mark at the beginning', () {
      final body = HttpParams(fromString: '?a=b&c=d&?e=f');
      expect(body.getAll('a'), ['b']);
      expect(body.getAll('c'), ['d']);
      expect(body.getAll('?e'), ['f']);
    });

    test('rejects fromString together with fromObject', () {
      expect(() => HttpParams(fromString: 'a=b', fromObject: {'a': 'b'}), throwsA(isA<RuntimeError>()));
    });
  });

  group('lazy mutation', () {
    test('sets string, number and boolean parameters', () {
      final body = HttpParams(fromString: 'a=b');
      expect(body.set('a', 'c').toString(), 'a=c');
      expect(body.set('a', 1).toString(), 'a=1');
      expect(body.set('a', true).toString(), 'a=true');
    });

    test('appends string, number and boolean parameters', () {
      final body = HttpParams(fromString: 'a=b');
      expect(body.append('a', 'c').toString(), 'a=b&a=c');
      expect(body.append('a', 1).toString(), 'a=b&a=1');
      expect(body.append('a', true).toString(), 'a=b&a=true');
    });

    test('does not mutate a materialized source when appending', () {
      final source = HttpParams().append('a', 'b');
      expect(source.getAll('a'), ['b']);
      final clone = source.append('a', 'c');
      expect(clone.getAll('a'), ['b', 'c']);
      expect(source.getAll('a'), ['b']);
    });

    test('appends all parameters', () {
      expect(
          HttpParams(fromString: 'a=a1&b=b1').appendAll({
            'a': ['a2', 'a3'],
            'b': 'b2'
          }).toString(),
          'a=a1&a=a2&a=a3&b=b1&b=b2');
      expect(
          HttpParams(fromString: 'a=1&b=b1').appendAll({
            'a': [2, 3],
            'b': 'b2'
          }).toString(),
          'a=1&a=2&a=3&b=b1&b=b2');
      expect(
          HttpParams(fromString: 'a=true&b=b1').appendAll({
            'a': [true, false],
            'b': 'b2'
          }).toString(),
          'a=true&a=true&a=false&b=b1&b=b2');
      expect(
          HttpParams(fromString: 'a=true&b=b1').appendAll({
            'a': [true, 0, 'a1'],
            'b': 'b2'
          }).toString(),
          'a=true&a=true&a=0&a=a1&b=b1&b=b2');
    });

    test('deletes parameters', () {
      expect(HttpParams(fromString: 'a=b&c=d&e=f').delete('c').toString(), 'a=b&e=f');
      final s = HttpParams(fromString: 'a=b&c=d&e=f');
      expect(s.delete('c', 'z').toString(), 'a=b&c=d&e=f');
      expect(s.delete('c', 'd').toString(), 'a=b&e=f');
      final n = HttpParams(fromString: 'a=b&c=1&e=f');
      expect(n.delete('c', 2).toString(), 'a=b&c=1&e=f');
      expect(n.delete('c', 1).toString(), 'a=b&e=f');
      final b = HttpParams(fromString: 'a=b&c=true&e=f');
      expect(b.delete('c', false).toString(), 'a=b&c=true&e=f');
      expect(b.delete('c', true).toString(), 'a=b&e=f');
    });

    test('chains mutations', () {
      final body = HttpParams(fromString: 'a=b&c=d&e=f');
      expect(body.append('e', 'y').delete('c').set('a', 'x').append('e', 'z').toString(), 'a=x&e=f&e=y&e=z');
    });

    test('deletes one value of a parameter', () {
      expect(
          HttpParams(fromString: 'a=1&a=2&a=3&a=4&a=5').delete('a', '2').delete('a', '4').getAll('a'), ['1', '3', '5']);
      expect(HttpParams(fromString: 'a=0&a=1&a=2&a=3&a=4&a=5').delete('a', 0).delete('a', 4).getAll('a'),
          ['1', '2', '3', '5']);
      expect(HttpParams(fromString: 'a=false&a=true&a=false').delete('a', false).getAll('a'), ['true', 'false']);
    });

    test('does not mutate a materialized source when deleting a value', () {
      final source = HttpParams().append('a', '1').append('a', '2');
      expect(source.getAll('a'), ['1', '2']);
      final clone = source.delete('a', '1');
      expect(clone.getAll('a'), ['2']);
      expect(source.getAll('a'), ['1', '2']);
    });

    test('does not repeat mutations that have already been materialized', () {
      final mutated = HttpParams(fromString: 'a=b').append('a', 'c');
      expect(mutated.toString(), 'a=b&a=c');
      final mutated2 = mutated.append('c', 'd');
      expect(mutated.toString(), 'a=b&a=c');
      expect(mutated2.toString(), 'a=b&a=c&c=d');
    });
  });

  group('read operations', () {
    test('gives null if a parameter is not set', () {
      final body = HttpParams(fromString: 'a=b&c=d');
      expect(body.get('e'), isNull);
      expect(body.getAll('e'), isNull);
    });

    test('gives an accurate list of keys', () {
      expect(HttpParams(fromString: 'a=1&b=2&c=3&d=4').keys(), ['a', 'b', 'c', 'd']);
    });
  });

  test('encodes parameters', () {
    expect(HttpParams(fromString: 'a=standard_chars').toString(), 'a=standard_chars');
    expect(HttpParams(fromString: r'a=1 2 3&b=mail@test&c=3_^[]$&d=eq=1&e=1+1').toString(),
        r'a=1%202%203&b=mail@test&c=3_%5E%5B%5D$&d=eq=1&e=1%2B1');
  });

  group('toString', () {
    test('stringifies string params', () {
      expect(HttpParams(fromObject: {'a': '', 'b': '2', 'c': '3'}).toString(), 'a=&b=2&c=3');
      expect(
          HttpParams(fromObject: {
            'a': '',
            'b': ['21', '22'],
            'c': '3'
          }).toString(),
          'a=&b=21&b=22&c=3');
    });

    test('stringifies number params', () {
      final body = HttpParams(fromObject: {'a': '', 'b': 2, 'c': 3});
      expect(body.toString(), 'a=&b=2&c=3');
      expect(body.get('b'), '2');
      final arr = HttpParams(fromObject: {
        'a': '',
        'b': [21, 22],
        'c': 3
      });
      expect(arr.toString(), 'a=&b=21&b=22&c=3');
      expect(arr.getAll('b'), ['21', '22']);
    });

    test('stringifies boolean params', () {
      final body = HttpParams(fromObject: {'a': '', 'b': true, 'c': 3});
      expect(body.toString(), 'a=&b=true&c=3');
      expect(body.get('b'), 'true');
      final arr = HttpParams(fromObject: {
        'a': '',
        'b': [true, false],
        'c': 3
      });
      expect(arr.toString(), 'a=&b=true&b=false&c=3');
      expect(arr.getAll('b'), ['true', 'false']);
    });

    test('stringifies array params of different types', () {
      expect(
          HttpParams(fromObject: {
            'a': ['', false, 3]
          }).toString(),
          'a=&a=false&a=3');
    });

    test('omits empty array params', () {
      final body = HttpParams(fromObject: {'a': '', 'b': <String>[], 'c': '3'});
      expect(body.has('b'), isFalse);
      expect(body.get('b'), isNull);
      expect(body.getAll('b'), isNull);
      expect(body.keys(), ['a', 'c']);
      expect(body.get('a'), '');
      expect(body.toString(), 'a=&c=3');
    });
  });

  test('custom encoders are used', () {
    final params = HttpParams(fromObject: {'a': 'x y'}, encoder: const _UpperCodec());
    expect(params.toString(), 'A=X Y');
  });
}

class _UpperCodec implements HttpParameterCodec {
  const _UpperCodec();
  @override
  String encodeKey(String key) => key.toUpperCase();
  @override
  String encodeValue(String value) => value.toUpperCase();
  @override
  String decodeKey(String key) => key;
  @override
  String decodeValue(String value) => value;
}
