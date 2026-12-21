// Port of angular-cli/packages/angular/ssr/test/utils/url_spec.ts (22.3.0).
library;

import 'package:ngx_next/src/ssr/url.dart';
import 'package:test/test.dart';

void main() {
  group('URL Utils', () {
    group('stripTrailingSlash', () {
      test('should remove trailing slash from URL', () => expect(stripTrailingSlash('/path/'), '/path'));
      test('should not modify URL if no trailing slash is present', () => expect(stripTrailingSlash('/path'), '/path'));
      test('should handle empty URL', () => expect(stripTrailingSlash(''), ''));
      test('should handle URL with only a trailing slash', () => expect(stripTrailingSlash('/'), '/'));
    });

    group('stripLeadingSlash', () {
      test('should remove leading slash from URL', () => expect(stripLeadingSlash('/path/'), 'path/'));
      test('should not modify URL if no leading slash is present', () => expect(stripLeadingSlash('path/'), 'path/'));
      test('should handle empty URL', () => expect(stripLeadingSlash(''), ''));
      test('should handle URL with only a leading slash', () => expect(stripLeadingSlash('/'), '/'));
    });

    group('addLeadingSlash', () {
      test('should add a leading slash to a URL without one', () {
        expect(addLeadingSlash('path'), '/path');
        expect(addLeadingSlash('path/'), '/path/');
      });
      test('should not modify URL if it already has a leading slash', () => expect(addLeadingSlash('/path/'), '/path/'));
      test('should handle empty URL', () => expect(addLeadingSlash(''), '/'));
    });

    group('addTrailingSlash', () {
      test('should add a trailing slash to a URL without one', () {
        expect(addTrailingSlash('path'), 'path/');
        expect(addTrailingSlash('/path'), '/path/');
      });
      // As in the spec, which checks addLeadingSlash here.
      test('should not modify URL if it already has a trailing slash', () => expect(addLeadingSlash('/path/'), '/path/'));
      test('should handle empty URL', () => expect(addLeadingSlash(''), '/'));
    });

    group('joinUrlParts', () {
      test('should join multiple URL parts with normalized slashes',
          () => expect(joinUrlParts(['', 'path/', '/to/resource']), '/path/to/resource'));
      test('should handle URL parts with leading and trailing slashes',
          () => expect(joinUrlParts(['/', '/path/', 'to/resource/']), '/path/to/resource'));
      test('should handle empty URL parts',
          () => expect(joinUrlParts(['', '', 'path', '', 'to/resource']), '/path/to/resource'));
      test('should handle an all-empty URL parts', () => expect(joinUrlParts(['', '']), '/'));
      test('should normalize parts with multiple leading and trailing slashes',
          () => expect(joinUrlParts(['//path//', '///to///', '//resource//']), '/path/to/resource'));
      test('should handle a single part', () => expect(joinUrlParts(['path']), '/path'));
      test('should handle parts containing only slashes', () => expect(joinUrlParts(['//', '///']), '/'));
      test('should preserve trailing slashes in query parameters and fragments', () {
        expect(joinUrlParts(['/', '/login?next=/a/']), '/login?next=/a/');
        expect(joinUrlParts(['/', '/login#section/']), '/login#section/');
        expect(joinUrlParts(['/base/', '/foo/?next=/a/#section/']), '/base/foo?next=/a/#section/');
        expect(joinUrlParts(['/base/', '/login/#section?next=/a/']), '/base/login#section?next=/a/');
        expect(joinUrlParts(['/base/', '/?next=/a/']), '/base?next=/a/');
        expect(joinUrlParts(['/', '/?next=/a/']), '/?next=/a/');
        expect(joinUrlParts(['', '///evil.com?a=/']), '/evil.com?a=/');
        expect(joinUrlParts(['/login/?next=/a/', '']), '/login?next=/a/');
        expect(joinUrlParts(['/base/', '/login/?next=/a/', '', '']), '/base/login?next=/a/');
        expect(joinUrlParts(['/login/#section/', '']), '/login#section/');
      });
    });

    group('stripIndexHtmlFromURL', () {
      final cases = <(String, String, String)>[
        ('should remove /index.html from the end of the URL path', 'http://www.example.com/page/index.html',
            'http://www.example.com/page'),
        ('should not modify the URL if /index.html is not present', 'http://www.example.com/page',
            'http://www.example.com/page'),
        ('should handle URLs without a path', 'http://www.example.com/index.html', 'http://www.example.com/'),
        ('should not modify the URL if /index.html is in the middle of the path',
            'http://www.example.com/index.html/page', 'http://www.example.com/index.html/page'),
        ('should handle URLs with query parameters and /index.html at the end',
            'http://www.example.com/page/index.html?query=123', 'http://www.example.com/page?query=123'),
        ('should handle URLs with a fragment and /index.html at the end',
            'http://www.example.com/page/index.html#section', 'http://www.example.com/page#section'),
        ('should handle URLs with both query parameters and fragments and /index.html at the end',
            'http://www.example.com/page/index.html?query=123#section', 'http://www.example.com/page?query=123#section'),
        ('should handle URLs with HTTPS scheme and /index.html at the end', 'https://www.example.com/page/index.html',
            'https://www.example.com/page'),
      ];
      for (final (name, url, expected) in cases) {
        test(name, () => expect(stripIndexHtmlFromUrl(Uri.parse(url)).toString(), expected));
      }
    });

    group('buildUrlWithParams', () {
      test('should return the same URL when there are no placeholders in the toUrl', () {
        // No placeholders: the URL as it is.
        expect(buildUrlWithParams('/static/path', '/base/path'), '/static/path');
      });

      test('should replace placeholders with corresponding segments from the base URL path', () {
        expect(buildUrlWithParams('/*/*/details', '/base/path'), '/base/path/details');
      });

      test('should replace positional placeholders with the segments at those positions', () {
        expect(buildUrlWithParams('/user/*1/*0', '/a/b'), '/user/b/a');
      });

      test('should replace a positional placeholder followed by a query or fragment', () {
        expect(buildUrlWithParams('/user/*0?returnTo=/a//b/', '/a'), '/user/a?returnTo=/a//b/');
        expect(buildUrlWithParams('/user/*0#top', '/a'), '/user/a#top');
      });

      test('should throw an error if the toUrl does not start with "/"', () {
        expect(
            () => buildUrlWithParams('details', '/base/path'),
            throwsA(isA<ArgumentError>().having(
                (e) => e.message, 'message', "Invalid toUrl: The string must start with a '/'. Received: 'details'")));
      });

      test('should replace query placeholders with the values of the source parameters', () {
        expect(buildUrlWithParams('/search?q=:term&p=:page&static=a=:b#top', '/from', '?term=big+cats&term=a:b@c&page=2'),
            '/search?q=big%20cats&q=a:b@c&p=2&static=a%3D:b#top');
      });

      test('should set query parameters whose source parameter is missing to undefined', () {
        expect(buildUrlWithParams('/search?q=:term&static=1', '/from', ''), '/search?q=undefined&static=1');
      });

      test('should not replace placeholders of repeated query parameters', () {
        expect(buildUrlWithParams('/search?q=:a&q=:b', '/from', '?a=1&b=2'), '/search?q=:a&q=:b');
      });
    });

    group('stripMatrixParams', () {
      test('should remove a single matrix parameter', () => expect(stripMatrixParams('/path;param=value'), '/path'));
      test('should remove multiple matrix parameters in the same segment',
          () => expect(stripMatrixParams('/path;p1=v1;p2=v2'), '/path'));
      test('should remove matrix parameters from multiple segments',
          () => expect(stripMatrixParams('/path;p1=v1/to;p2=v2/resource'), '/path/to/resource'));
      test('should not modify a path without matrix parameters',
          () => expect(stripMatrixParams('/path/to/resource'), '/path/to/resource'));
      test('should handle a root path with matrix parameters', () => expect(stripMatrixParams('/;p1=v1'), '/'));
      test('should handle an empty string', () => expect(stripMatrixParams(''), ''));
    });

    group('parseUrl and serializePathSegments', () {
      test('should parse path segments and query parameters into discriminated unions', () {
        final parsed = parseUrl('/user/:id/*/details/*0/**?q=:term&q2=:a&q2=:b&static=1#section');
        expect(parsed.isAbsolute, isTrue);
        expect(parsed.hasDynamicSegments, isTrue);
        expect(parsed.hasDynamicQueryParams, isTrue);
        expect(parsed.fragment, 'section');
        expect(parsed.segments, const [
          StaticSegment('user'),
          ParamSegment('id'),
          WildcardSegment(),
          StaticSegment('details'),
          WildcardSegment(0),
          StaticSegment('**'),
        ]);
        expect(parsed.queryParams, const [
          ParamQueryParam('q', 'term'),
          StaticQueryParam('q2', [':a', ':b']),
          StaticQueryParam('static', '1'),
        ]);
        expect(serializePathSegments(parsed.segments), '/user/:id/*/details/*0/**');
      });

      test('should normalize leading, trailing, and consecutive slashes in parsePathSegments', () {
        expect(parsePathSegments('///a//b/:c//'), const [StaticSegment('a'), StaticSegment('b'), ParamSegment('c')]);
        expect(serializePathSegments(const []), '/');
      });
    });
  });
}
