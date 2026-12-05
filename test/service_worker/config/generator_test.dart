// Port of angular/packages/service-worker/config/test/generator_spec.ts.
//
// Jasmine's `toEqual` ignores properties whose value is `undefined`; the
// ngx_next generator omits them (as `JSON.stringify` does), so they are left
// out of the expectations below.
import 'dart:async';

import 'package:ngx_next/src/service_worker/config/generator.dart';
import 'package:ngx_next/src/service_worker/config/in.dart';
import 'package:ngx_next/src/service_worker/config/testing/mock.dart';
import 'package:test/test.dart';

int _clock() => 1234567890123;

Future<Map<String, Object?>> _process(Generator gen, Map<String, Object?> config) =>
    gen.process(Config.fromJson(config));

const List<Map<String, Object?>> _defaultNavigationUrls = [
  {'positive': true, 'regex': r'^\/.*$'},
  {'positive': false, 'regex': r'^\/(?:.+\/)?[^/]*\.[^/]*$'},
  {'positive': false, 'regex': r'^\/(?:.+\/)?[^/]*__[^/]*$'},
  {'positive': false, 'regex': r'^\/(?:.+\/)?[^/]*__[^/]*\/.*$'},
];

/// A [MockFilesystem] whose successive `list()` calls complete after the
/// given delays (Angular's `spyOn(fs, 'list').and.returnValues(...)`).
class _DelayedListFilesystem extends MockFilesystem {
  _DelayedListFilesystem(super.files, this._delays);
  final List<Duration> _delays;
  var _calls = 0;

  @override
  Future<List<String>> list(String dir) async {
    final files = await super.list(dir);
    await Future<void>.delayed(_delays[_calls++]);
    return files.toList();
  }
}

void main() {
  group('Generator', () {
    test('generates a correct config', () async {
      final fs = MockFilesystem({
        '/index.html': 'This is a test',
        '/main.css': 'This is a CSS file',
        '/main.js': 'This is a JS file',
        '/main.ts': 'This is a TS file',
        '/test.txt': 'Another test',
        '/foo/test.html': 'Another test',
        '/ignored/x.html': 'should be ignored',
      });
      final gen = Generator(fs, '/test', clock: _clock);
      final config = await _process(gen, {
        'appData': {'test': true},
        'index': '/index.html',
        'assetGroups': [
          {
            'name': 'test',
            'resources': {
              'files': ['/**/*.html', '/**/*.?s', '!/ignored/**', '/**/*.txt'],
              'urls': ['/absolute/**', '/some/url?with+escaped+chars', 'relative/*.txt'],
            },
          },
        ],
        'dataGroups': [
          {
            'name': 'other',
            'urls': ['/api/**', 'relapi/**', 'https://example.com/**/*?with+escaped+chars'],
            'cacheConfig': {'maxSize': 100, 'maxAge': '3d', 'timeout': '1m'},
          },
        ],
        'navigationUrls': [
          '/included/absolute/**',
          '!/excluded/absolute/**',
          '/included/some/url/with+escaped+chars',
          '!excluded/relative/*.txt',
          '!/api/?*',
          'http://example.com/included',
          '!http://example.com/excluded',
        ],
        'applicationMaxAge': '1d',
      });

      expect(config, {
        'configVersion': 1,
        'timestamp': 1234567890123,
        'appData': {'test': true},
        'index': '/test/index.html',
        'assetGroups': [
          {
            'name': 'test',
            'installMode': 'prefetch',
            'updateMode': 'prefetch',
            'urls': [
              '/test/foo/test.html',
              '/test/index.html',
              '/test/main.js',
              '/test/main.ts',
              '/test/test.txt',
            ],
            'patterns': [
              r'\/absolute\/.*',
              r'\/some\/url\?with\+escaped\+chars',
              r'\/test\/relative\/[^/]*\.txt',
            ],
            'cacheQueryOptions': {'ignoreVary': true},
          },
        ],
        'dataGroups': [
          {
            'name': 'other',
            'patterns': [
              r'\/api\/.*',
              r'\/test\/relapi\/.*',
              r'https:\/\/example\.com\/(?:.+\/)?[^/]*\?with\+escaped\+chars',
            ],
            'strategy': 'performance',
            'maxSize': 100,
            'maxAge': 259200000,
            'timeoutMs': 60000,
            'version': 1,
            'cacheQueryOptions': {'ignoreVary': true},
          },
        ],
        'navigationUrls': [
          {'positive': true, 'regex': r'^\/included\/absolute\/.*$'},
          {'positive': false, 'regex': r'^\/excluded\/absolute\/.*$'},
          {'positive': true, 'regex': r'^\/included\/some\/url\/with\+escaped\+chars$'},
          {'positive': false, 'regex': r'^\/test\/excluded\/relative\/[^/]*\.txt$'},
          {'positive': false, 'regex': r'^\/api\/[^/][^/]*$'},
          {'positive': true, 'regex': r'^http:\/\/example\.com\/included$'},
          {'positive': false, 'regex': r'^http:\/\/example\.com\/excluded$'},
        ],
        'navigationRequestStrategy': 'performance',
        'applicationMaxAge': 86400000,
        'hashTable': {
          '/test/foo/test.html': '18f6f8eb7b1c23d2bb61bff028b83d867a9e4643',
          '/test/index.html': 'a54d88e06612d820bc3be72877c74f257b561b19',
          '/test/main.js': '41347a66676cdc0516934c76d9d13010df420f2c',
          '/test/main.ts': '7d333e31f0bfc4f8152732bb211a93629484c035',
          '/test/test.txt': '18f6f8eb7b1c23d2bb61bff028b83d867a9e4643',
        },
      });
    });

    test('assigns files to the first matching asset-group (unaffected by file-system access delays)', () async {
      // Simulate fluctuating file-system access delays.
      final fs = _DelayedListFilesystem({
        '/index.html': 'This is a test',
        '/foo/script-1.js': 'This is script 1',
        '/foo/script-2.js': 'This is script 2',
        '/bar/script-3.js': 'This is script 3',
        '/bar/script-4.js': 'This is script 4',
        '/qux/script-5.js': 'This is script 5',
      }, const [
        Duration(milliseconds: 20),
        Duration(milliseconds: 30),
        Duration(milliseconds: 10)
      ]);

      final gen = Generator(fs, '', clock: _clock);
      final config = await _process(gen, {
        'index': '/index.html',
        'assetGroups': [
          {
            'name': 'group-foo',
            'resources': {
              'files': ['/foo/**/*.js']
            },
          },
          {
            'name': 'group-bar',
            'resources': {
              'files': ['/bar/**/*.js']
            },
          },
          {
            'name': 'group-fallback',
            'resources': {
              'files': ['/**/*.js']
            },
          },
        ],
      });

      expect(config, {
        'configVersion': 1,
        'timestamp': 1234567890123,
        'index': '/index.html',
        'assetGroups': [
          {
            'name': 'group-foo',
            'installMode': 'prefetch',
            'updateMode': 'prefetch',
            'cacheQueryOptions': {'ignoreVary': true},
            'urls': ['/foo/script-1.js', '/foo/script-2.js'],
            'patterns': <Object?>[],
          },
          {
            'name': 'group-bar',
            'installMode': 'prefetch',
            'updateMode': 'prefetch',
            'cacheQueryOptions': {'ignoreVary': true},
            'urls': ['/bar/script-3.js', '/bar/script-4.js'],
            'patterns': <Object?>[],
          },
          {
            'name': 'group-fallback',
            'installMode': 'prefetch',
            'updateMode': 'prefetch',
            'cacheQueryOptions': {'ignoreVary': true},
            'urls': ['/qux/script-5.js'],
            'patterns': <Object?>[],
          },
        ],
        'dataGroups': <Object?>[],
        'hashTable': {
          '/bar/script-3.js': 'bc0a9b488b5707757c491ddac66f56304310b6b1',
          '/bar/script-4.js': 'b7782e97a285f1f6e62feca842384babaa209040',
          '/foo/script-1.js': '3cf257d7ef7e991898f8506fd408cab4f0c2de91',
          '/foo/script-2.js': '9de2ba54065bb9d610bce51beec62e35bea870a7',
          '/qux/script-5.js': '3dceafdc0a1b429718e45fbf8e3005dd767892de',
        },
        'navigationUrls': _defaultNavigationUrls,
        'navigationRequestStrategy': 'performance',
      });
    });

    test('uses default `navigationUrls` if not provided', () async {
      final fs = MockFilesystem({'/index.html': 'This is a test'});
      final gen = Generator(fs, '/test', clock: _clock);
      final config = await _process(gen, {'index': '/index.html'});

      expect(config, {
        'configVersion': 1,
        'timestamp': 1234567890123,
        'index': '/test/index.html',
        'assetGroups': <Object?>[],
        'dataGroups': <Object?>[],
        'navigationUrls': _defaultNavigationUrls,
        'navigationRequestStrategy': 'performance',
        'hashTable': <String, Object?>{},
      });
    });

    test('throws if the obsolete `versionedFiles` is used', () async {
      final fs = MockFilesystem({'/index.html': 'This is a test', '/main.js': 'This is a JS file'});
      final gen = Generator(fs, '/test', clock: _clock);

      await expectLater(
        _process(gen, {
          'index': '/index.html',
          'assetGroups': [
            {
              'name': 'test',
              'resources': {
                'files': ['/*.html'],
                'versionedFiles': ['/*.js'],
              },
            },
          ],
        }),
        throwsA(isA<StateError>().having(
            (e) => e.message,
            'message',
            "Asset-group 'test' in 'ngsw-config.json' uses the 'versionedFiles' option, "
                "which is no longer supported. Use 'files' instead.")),
      );
    });

    test('generates a correct config with `cacheOpaqueResponses`', () async {
      final fs = MockFilesystem({'/index.html': 'This is a test'});
      final gen = Generator(fs, '/', clock: _clock);
      Map<String, Object?> group(String name, String url, String strategy, bool? opaque) => {
            'name': name,
            'urls': [url],
            'cacheConfig': {
              if (opaque != null) 'cacheOpaqueResponses': opaque,
              'maxAge': '3d',
              'maxSize': 100,
              'strategy': strategy,
            },
          };
      final config = await _process(gen, {
        'index': '/index.html',
        'dataGroups': [
          group('freshness-undefined', '/api/1/**', 'freshness', null),
          group('freshness-false', '/api/2/**', 'freshness', false),
          group('freshness-true', '/api/3/**', 'freshness', true),
          group('performance-undefined', '/api/4/**', 'performance', null),
          group('performance-false', '/api/5/**', 'performance', false),
          group('performance-true', '/api/6/**', 'performance', true),
        ],
      });

      Map<String, Object?> expected(String name, String pattern, String strategy, bool? opaque) => {
            'name': name,
            'patterns': [pattern],
            'strategy': strategy,
            'maxSize': 100,
            'maxAge': 259200000,
            'version': 1,
            if (opaque != null) 'cacheOpaqueResponses': opaque,
            'cacheQueryOptions': {'ignoreVary': true},
          };
      expect(config, {
        'configVersion': 1,
        'timestamp': 1234567890123,
        'index': '/index.html',
        'assetGroups': <Object?>[],
        'dataGroups': [
          expected('freshness-undefined', r'\/api\/1\/.*', 'freshness', null),
          expected('freshness-false', r'\/api\/2\/.*', 'freshness', false),
          expected('freshness-true', r'\/api\/3\/.*', 'freshness', true),
          expected('performance-undefined', r'\/api\/4\/.*', 'performance', null),
          expected('performance-false', r'\/api\/5\/.*', 'performance', false),
          expected('performance-true', r'\/api\/6\/.*', 'performance', true),
        ],
        'navigationUrls': _defaultNavigationUrls,
        'navigationRequestStrategy': 'performance',
        'hashTable': <String, Object?>{},
      });
    });

    test('generates a correct config with `cacheQueryOptions`', () async {
      final fs = MockFilesystem({'/index.html': 'This is a test', '/main.js': 'This is a JS file'});
      final gen = Generator(fs, '/', clock: _clock);
      final config = await _process(gen, {
        'index': '/index.html',
        'assetGroups': [
          {
            'name': 'test',
            'resources': {
              'files': ['/**/*.html', '/**/*.?s'],
            },
            'cacheQueryOptions': {'ignoreSearch': true},
          },
        ],
        'dataGroups': [
          {
            'name': 'other',
            'urls': ['/api/**'],
            'cacheConfig': {
              'maxAge': '3d',
              'maxSize': 100,
              'strategy': 'performance',
              'timeout': '1m',
              'refreshAhead': '1h',
            },
            'cacheQueryOptions': {'ignoreSearch': false},
          },
        ],
      });

      expect(config, {
        'configVersion': 1,
        'timestamp': 1234567890123,
        'index': '/index.html',
        'assetGroups': [
          {
            'name': 'test',
            'installMode': 'prefetch',
            'updateMode': 'prefetch',
            'urls': ['/index.html', '/main.js'],
            'patterns': <Object?>[],
            'cacheQueryOptions': {'ignoreSearch': true, 'ignoreVary': true},
          },
        ],
        'dataGroups': [
          {
            'name': 'other',
            'patterns': [r'\/api\/.*'],
            'strategy': 'performance',
            'maxSize': 100,
            'maxAge': 259200000,
            'timeoutMs': 60000,
            'refreshAheadMs': 3600000,
            'version': 1,
            'cacheQueryOptions': {'ignoreSearch': false, 'ignoreVary': true},
          },
        ],
        'navigationUrls': _defaultNavigationUrls,
        'navigationRequestStrategy': 'performance',
        'hashTable': {
          '/index.html': 'a54d88e06612d820bc3be72877c74f257b561b19',
          '/main.js': '41347a66676cdc0516934c76d9d13010df420f2c',
        },
      });
    });

    test("doesn't exceed concurrency limit", () async {
      const fileCount = 600;
      final files = {
        '/index.html': 'This is a test',
        for (var i = 0; i < fileCount; i++) '/test$i.js': 'This is a test $i',
      };
      final fs = HashTrackingMockFilesystem(files);
      final gen = Generator(fs, '/', clock: _clock);
      final config = await _process(gen, {
        'index': '/index.html',
        'assetGroups': [
          {
            'name': 'test',
            'resources': {
              'files': ['/*.js']
            },
          },
        ],
      });
      expect(fs.maxConcurrentHashings, lessThanOrEqualTo(500));
      expect(fs.maxConcurrentHashings, greaterThan(1));
      expect((config['hashTable']! as Map).length, fileCount);
    });

    group('processNavigationUrls()', () {
      const customNavigationUrls = [
        'https://host/positive/external/**',
        '!https://host/negative/external/**',
        '/positive/absolute/**',
        '!/negative/absolute/**',
        'positive/relative/**',
        '!negative/relative/**',
      ];

      test('uses the default `navigationUrls` if not provided', () {
        expect(processNavigationUrls('/'), _defaultNavigationUrls);
      });

      test('prepends `baseHref` to relative URL patterns only', () {
        expect(processNavigationUrls('/base/href/', customNavigationUrls), [
          {'positive': true, 'regex': r'^https:\/\/host\/positive\/external\/.*$'},
          {'positive': false, 'regex': r'^https:\/\/host\/negative\/external\/.*$'},
          {'positive': true, 'regex': r'^\/positive\/absolute\/.*$'},
          {'positive': false, 'regex': r'^\/negative\/absolute\/.*$'},
          {'positive': true, 'regex': r'^\/base\/href\/positive\/relative\/.*$'},
          {'positive': false, 'regex': r'^\/base\/href\/negative\/relative\/.*$'},
        ]);
      });

      test('strips a leading single `.` from a relative `baseHref`', () {
        expect(processNavigationUrls('./relative/base/href/', customNavigationUrls), [
          {'positive': true, 'regex': r'^https:\/\/host\/positive\/external\/.*$'},
          {'positive': false, 'regex': r'^https:\/\/host\/negative\/external\/.*$'},
          {'positive': true, 'regex': r'^\/positive\/absolute\/.*$'},
          {'positive': false, 'regex': r'^\/negative\/absolute\/.*$'},
          {'positive': true, 'regex': r'^\/relative\/base\/href\/positive\/relative\/.*$'},
          {'positive': false, 'regex': r'^\/relative\/base\/href\/negative\/relative\/.*$'},
        ]);

        // We can't correctly handle double dots in `baseHref`, so leave them
        // as literal matches.
        expect(processNavigationUrls('../double/dots/', customNavigationUrls), [
          {'positive': true, 'regex': r'^https:\/\/host\/positive\/external\/.*$'},
          {'positive': false, 'regex': r'^https:\/\/host\/negative\/external\/.*$'},
          {'positive': true, 'regex': r'^\/positive\/absolute\/.*$'},
          {'positive': false, 'regex': r'^\/negative\/absolute\/.*$'},
          {'positive': true, 'regex': r'^\.\.\/double\/dots\/positive\/relative\/.*$'},
          {'positive': false, 'regex': r'^\.\.\/double\/dots\/negative\/relative\/.*$'},
        ]);
      });
    });

    test('stringifyControl() is JSON.stringify(control, null, 2)', () async {
      final fs = MockFilesystem({'/index.html': 'This is a test'});
      final config = await _process(Generator(fs, '/', clock: _clock), {
        'index': '/index.html',
        'appData': {'v': 1.5}
      });
      expect(stringifyControl(config),
          startsWith('{\n  "configVersion": 1,\n  "timestamp": 1234567890123,\n  "appData": {\n    "v": 1.5\n  },\n  "index": "/index.html",\n  "assetGroups": [],\n'));
    });
  });
}
