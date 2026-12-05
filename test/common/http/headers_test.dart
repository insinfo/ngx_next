// Port of angular/packages/common/http/test/headers_spec.ts.
import 'package:ngx_next/http.dart';
import 'package:test/test.dart';

void main() {
  group('HttpHeaders initialization', () {
    test('conforms to spec', () {
      final headers = HttpHeaders({
        'Content-Type': 'image/jpeg',
        'Accept-Charset': 'utf-8',
        'X-My-Custom-Header': 'Zeke are cool',
      });
      expect(headers.get('Content-Type'), 'image/jpeg');
    });

    test('merges values in provided dictionary', () {
      final headers = HttpHeaders({'foo': 'bar'});
      expect(headers.get('foo'), 'bar');
      expect(headers.getAll('foo'), ['bar']);
    });

    test('lazily appends values', () {
      final src = HttpHeaders();
      final a = src.append('foo', 'a');
      final b = a.append('foo', 'b');
      final c = b.append('foo', 'c');
      expect(src.getAll('foo'), isNull);
      expect(a.getAll('foo'), ['a']);
      expect(b.getAll('foo'), ['a', 'b']);
      expect(c.getAll('foo'), ['a', 'b', 'c']);
    });

    test('keeps the last value when initialized from an object', () {
      final headers = HttpHeaders({'foo': 'first', 'fOo': 'second'});
      expect(headers.getAll('foo'), ['second']);
    });

    test('keeps all values when initialized from entries with duplicates', () {
      final headers = HttpHeaders.fromEntries(const [
        MapEntry('Set-Cookie', 'cookie1=foo'),
        MapEntry('Set-Cookie', 'cookie2=bar'),
      ]);
      expect(headers.getAll('Set-Cookie'), ['cookie1=foo', 'cookie2=bar']);
    });

    test('throws for unsupported header values', () {
      final headers = HttpHeaders({'foo': Object()});
      expect(
          () => headers.get('foo'),
          throwsA(predicate((e) => '$e'.contains(
              'Unexpected value of the `foo` header provided. Expecting either a string, a number or an array'))));
    });

    test('accepts numbers and arrays', () {
      expect(HttpHeaders({'Content-Length': 100}).get('Content-Length'), '100');
      expect(
          HttpHeaders({
            'some-key': [123]
          }).get('some-key'),
          '123');
      expect(
          HttpHeaders({
            'some-key': ['myValue']
          }).get('some-key'),
          'myValue');
      expect(HttpHeaders({'n': 1.0}).get('n'), '1');
    });
  });

  group('.set()', () {
    test('clears all values and re-sets for the provided key', () {
      final headers = HttpHeaders({'foo': 'bar'});
      expect(headers.get('foo'), 'bar');
      final second = headers.set('foo', 'baz');
      expect(second.get('foo'), 'baz');
      final third = headers.set('fOO', 'bat');
      expect(third.get('foo'), 'bat');
    });

    test('preserves the case of the first call', () {
      final third = HttpHeaders().set('fOo', 'baz').set('foo', 'bat');
      expect(third.keys(), ['fOo']);
    });
  });

  group('.get()', () {
    test('is case insensitive', () {
      final headers = HttpHeaders({'foo': 'baz'});
      expect(headers.get('foo'), 'baz');
      expect(headers.get('FOO'), 'baz');
    });

    test('returns null if the header is not present', () {
      final headers = HttpHeaders({'bar': <String>[]});
      expect(headers.get('bar'), isNull);
      expect(headers.get('foo'), isNull);
    });
  });

  group('.getAll()', () {
    test('is case insensitive', () {
      final headers = HttpHeaders({
        'foo': ['bar', 'baz']
      });
      expect(headers.getAll('foo'), ['bar', 'baz']);
      expect(headers.getAll('FOO'), ['bar', 'baz']);
    });

    test('returns null if the header is not present', () {
      expect(HttpHeaders().getAll('foo'), isNull);
    });
  });

  group('.delete', () {
    test('is case insensitive', () {
      final headers = HttpHeaders({'foo': 'baz'});
      expect(headers.has('foo'), isTrue);
      final second = headers.delete('foo');
      expect(second.has('foo'), isFalse);
      final third = second.set('foo', 'baz');
      expect(third.has('foo'), isTrue);
      expect(third.delete('FOO').has('foo'), isFalse);
    });

    test('deletes only the exact matching string value', () {
      final headers = HttpHeaders({
        'X-Scopes': ['tenant:alpha', 'tenant:alpha:archive']
      });
      expect(headers.delete('X-Scopes', 'tenant:alpha:archive').getAll('X-Scopes'), ['tenant:alpha']);
    });

    test('deletes only exact matching values from an array', () {
      final headers = HttpHeaders({
        'X-Scopes': ['tenant:alpha', 'tenant:alpha:archive']
      });
      expect(headers.delete('X-Scopes', ['tenant:alpha:archive']).getAll('X-Scopes'), ['tenant:alpha']);
    });

    test('treats an empty string as a value to delete', () {
      expect(
          HttpHeaders({
            'foo': ['', 'bar']
          }).delete('foo', '').getAll('foo'),
          ['bar']);
    });
  });

  group('.append', () {
    test('appends a value to the list', () {
      final third = HttpHeaders().append('foo', 'bar').append('foo', 'baz');
      expect(third.get('foo'), 'bar');
      expect(third.getAll('foo'), ['bar', 'baz']);
    });

    test('does not mutate a materialized source', () {
      final source = HttpHeaders().set('foo', 'bar');
      expect(source.getAll('foo'), ['bar']);
      final clone = source.append('foo', 'baz');
      expect(clone.getAll('foo'), ['bar', 'baz']);
      expect(source.getAll('foo'), ['bar']);
    });

    test('preserves the case of the first call', () {
      expect(HttpHeaders().append('FOO', 'bar').append('foo', 'baz').keys(), ['FOO']);
    });
  });

  test('response header strings are parsed', () {
    const response = 'Date: Fri, 20 Nov 2015 01:45:26 GMT\n'
        'Content-Type: application/json; charset=utf-8\n'
        'Transfer-Encoding: chunked\n'
        'Connection: keep-alive';
    final headers = HttpHeaders.fromRawString(response);
    expect(headers.get('Date'), 'Fri, 20 Nov 2015 01:45:26 GMT');
    expect(headers.get('Content-Type'), 'application/json; charset=utf-8');
    expect(headers.get('Transfer-Encoding'), 'chunked');
    expect(headers.get('Connection'), 'keep-alive');
  });

  test('forEach visits every header with its original name', () {
    final seen = <String, List<String>>{};
    HttpHeaders({'A': '1'}).append('b', '2').append('B', '3').forEach((n, v) => seen[n] = v);
    expect(seen, {
      'A': ['1'],
      'b': ['2', '3'],
    });
  });
}
