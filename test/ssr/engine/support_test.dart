// Ports of the specs of the supporting parts of the server engine of
// angular-cli/packages/angular/ssr/test (22.3.0): utils/redirect_spec.ts,
// utils/promise_spec.ts, i18n_spec.ts, hooks_spec.ts and assets_spec.ts.
library;

import 'dart:async';

import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/ssr/engine_support.dart';
import 'package:ngx_next/src/ssr/fetch.dart';
import 'package:test/test.dart';

void main() {
  final defaultSink = consoleSink;

  group('Redirect Utils', () {
    group('createRedirectResponse', () {
      final warnings = <String>[];
      setUp(() {
        warnings.clear();
        consoleSink = (level, message) => warnings.add(message);
      });
      tearDown(() => consoleSink = defaultSink);

      test('should create a redirect response with default status 302', () {
        final response = createRedirectResponse('/home');
        expect(response.status, 302);
        expect(response.headers.get('Location'), '/home');
        expect(response.headers.get('Vary'), 'X-Forwarded-Prefix');
      });

      test('should create a redirect response with a custom status', () {
        final response = createRedirectResponse('/home', 301);
        expect(response.status, 301);
        expect(response.headers.get('Location'), '/home');
      });

      test('should allow providing additional headers', () {
        final response = createRedirectResponse('/home', 302, {'X-Custom': 'value'});
        expect(response.headers.get('X-Custom'), 'value');
        expect(response.headers.get('Location'), '/home');
        expect(response.headers.get('Vary'), 'X-Forwarded-Prefix');
      });

      test('should append to Vary header instead of overriding it', () {
        final response = createRedirectResponse('/home', 302, {'Location': '/evil', 'Vary': 'Host'});
        expect(response.headers.get('Location'), '/home');
        expect(response.headers.get('Vary'), 'X-Forwarded-Prefix, Host');
      });

      test('should NOT add duplicate X-Forwarded-Prefix if already present in Vary header', () {
        final response = createRedirectResponse('/home', 302, {'Vary': 'X-Forwarded-Prefix, Host'});
        expect(response.headers.get('Vary'), 'X-Forwarded-Prefix, Host');
      });

      test('should warn if Location header is provided in extra headers in dev mode', () {
        createRedirectResponse('/home', 302, {'Location': '/evil'});
        expect(warnings, contains('Location header "/evil" will be ignored and set to "/home".'));
      });

      test('should throw error for invalid redirect status code in dev mode', () {
        expect(() => createRedirectResponse('/home', 200),
            throwsA(isA<ArgumentError>().having((e) => e.message, 'message', contains('Invalid redirect status code: 200'))));
      });
    });
  });

  group('promiseWithAbort', () {
    test('should reject with an AbortError when the signal is aborted', () async {
      final abortController = AbortController();
      final future = promiseWithAbort(Future<void>.delayed(const Duration(milliseconds: 500)), abortController.signal,
          'Test operation');
      scheduleMicrotask(() => abortController.abort('Test reason'));
      await expectLater(future, throwsA(isA<AbortError>()));
    });

    test('should not reject if the signal is not aborted', () async {
      final future =
          promiseWithAbort(Future<void>.delayed(const Duration(milliseconds: 100)), AbortSignal.never(), 'Test operation');
      // Briefly: no rejection.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await expectLater(future, completes);
    });

    test('should reject with an AbortError and handle subsequent promise rejection when signal is already aborted',
        () async {
      final uncaught = <Object>[];
      await runZonedGuarded(() async {
        final abortController = AbortController()..abort('Already aborted');
        final underlying = Completer<void>();
        final future = promiseWithAbort(underlying.future, abortController.signal, 'Test operation');
        await expectLater(
            future,
            throwsA(isA<AbortError>()
                .having((e) => e.name, 'name', 'AbortError')
                .having((e) => e.message, 'message', contains('Test operation was aborted'))));
        // A late failure of the underlying future is not an uncaught error.
        underlying.completeError(StateError('Late failure'));
        await Future<void>.delayed(Duration.zero);
      }, (error, _) => uncaught.add(error));
      expect(uncaught, isEmpty);
    });
  });

  group('getPotentialLocaleIdFromUrl', () {
    final cases = <(String, String, String, String)>[
      ('should extract locale ID correctly when basePath is present', 'https://example.com/base/en/page', '/base', 'en'),
      ('should extract locale ID correctly when basePath has trailing slash', 'https://example.com/base/en/page', '/base/',
          'en'),
      ('should extract locale ID correctly when url has no trailing slash', 'https://example.com/base/en', '/base/', 'en'),
      ('should extract locale ID correctly when url no trailing slash', 'https://example.com/base/en/', '/base/', 'en'),
      ('should handle URL with no pathname after basePath', 'https://example.com/base/', '/base', ''),
      ('should handle URL where basePath is the entire pathname', 'https://example.com/base', '/base', ''),
      ('should handle complex basePath correctly', 'https://example.com/base/path/en/page', '/base/path', 'en'),
      ('should handle URL with query parameters and hash', 'https://example.com/base/en?query=param#hash', '/base', 'en'),
    ];
    for (final (name, url, basePath, expected) in cases) {
      test(name, () => expect(getPotentialLocaleIdFromUrl(Uri.parse(url), basePath), expected));
    }
  });

  group('getPreferredLocale', () {
    final cases = <(String, String, List<String>, String)>[
      ('should return the exact match with the highest quality value', 'en-GB;q=0.8,fr-FR;q=0.9',
          ['en-GB', 'fr-FR', 'fr-BE'], 'fr-FR'),
      ('should return the best match when no exact match is found, using language prefixes', 'en-GB;q=0.9,fr;q=0.8',
          ['fr-FR', 'de-DE', 'en-US'], 'en-US'),
      ('should match based on language prefix when no exact match is found', 'en-US;q=0.8,fr;q=0.9,en-GB;q=0.7',
          ['en-GB', 'fr-FR', 'de-DE'], 'en-GB'),
      ('should return the first available locale when no exact match or prefix is found', 'it-IT;q=0.8',
          ['en-GB', 'fr-FR', 'de-DE'], 'en-GB'),
      ('should return the first available locale when the header is empty', '', ['en-GB', 'fr-FR', 'de-DE'], 'en-GB'),
      ('should return the first available locale when the header is just "*"', '*', ['en-GB', 'fr-FR', 'de-DE'],
          'en-GB'),
      ('should return the first available locale when no valid languages are in header', 'xyz;q=0.5',
          ['en-GB', 'fr-FR', 'de-DE'], 'en-GB'),
      ('should return the closest match when no valid languages in header', 'en-XYZ;q=0.7,fr-XYZ;q=0.8',
          ['en-GB', 'fr-FR', 'de-DE'], 'fr-FR'),
      ('should ignore locales with quality 0 and choose the highest quality supported locale', 'en-GB;q=0,fr;q=0.9',
          ['en-GB', 'fr-FR', 'fr-BE'], 'fr-FR'),
      ('should select the highest quality supported locale as fallback, ignoring those with quality 0', 'en-GB;q=0',
          ['en-GB', 'fr-FR', 'fr-BE'], 'fr-FR'),
      ('should select the closest match based on quality before considering wildcard "*"',
          'fr-CH, fr;q=0.9, en;q=0.8, de;q=0.7, *;q=0.5', ['it-IT', 'fr-FR', 'de-DE'], 'fr-FR'),
      ('should select the first available locale when only the wildcard "*" matches', 'fr-CH, fr;q=0.9, *;q=0.5',
          ['it-IT', 'de-DE'], 'it-IT'),
    ];
    for (final (name, header, supportedLocales, expected) in cases) {
      test(name, () => expect(getPreferredLocale(header, supportedLocales), expected));
    }
  });

  group('Hooks', () {
    late Hooks hooks;
    final url = Uri.parse('http://example.com/');
    setUp(() => hooks = Hooks());

    group('on', () {
      test('should register a pre-transform hook', () {
        hooks.on('html:transform:pre', (ctx) async => '');
        expect(hooks.has('html:transform:pre'), isTrue);
      });

      test('should register multiple hooks under the same name', () {
        hooks
          ..on('html:transform:pre', (ctx) async => '')
          ..on('html:transform:pre', (ctx) async => '');
        expect(hooks.has('html:transform:pre'), isTrue);
      });
    });

    group('run', () {
      test('should execute pre-transform hooks in sequence', () async {
        hooks
          ..on('html:transform:pre', (ctx) async => '${ctx.html}1')
          ..on('html:transform:pre', (ctx) async => '${ctx.html}2');
        expect(await hooks.run('html:transform:pre', (html: 'start', url: url)), 'start12');
      });

      test('should return the context html if no hooks are registered', () async {
        expect(await hooks.run('html:transform:pre', (html: 'start', url: url)), 'start');
      });

      test('should throw an error for unknown hook names', () async {
        await expectLater(
            hooks.run('unknown:hook', (html: 'start', url: url)),
            throwsA(isA<ArgumentError>()
                .having((e) => e.message, 'message', 'Running hook "unknown:hook" is not supported.')));
      });
    });

    group('has', () {
      test('should return true if a hook is registered', () {
        hooks.on('html:transform:pre', (ctx) async => '');
        expect(hooks.has('html:transform:pre'), isTrue);
      });

      test('should return false if no hook is registered', () {
        expect(hooks.has('html:transform:pre'), isFalse);
      });
    });
  });

  group('ServerAsset', () {
    final assetManager = ServerAssets(AngularAppManifest(
      baseHref: '/',
      bootstrap: () async => throw UnimplementedError(),
      assets: {
        'index.server.html': ServerAsset(
            text: () async => '<html>Index</html>',
            size: 18,
            hash: 'f799132d0a09e0fef93c68a12e443527700eb59e6f67fcb7854c3a60ff082fde'),
        'index.other.html': ServerAsset(
            text: () async => '<html>Other</html>',
            size: 18,
            hash: '4a455a99366921d396f5d51c7253c4678764f5e9487f2c27baaa0f33553c8ce3'),
      },
    ));

    test('should retrieve and cache the content of index.server.html', () async {
      expect(await assetManager.getIndexServerHtml().text(), '<html>Index</html>');
    });

    test('should throw an error if the asset path does not exist', () {
      expect(() => assetManager.getServerAsset('nonexistent.html'),
          throwsA(isA<StateError>().having((e) => e.message, 'message', "Server asset 'nonexistent.html' does not exist.")));
    });

    test('should retrieve the content of index.other.html', () async {
      expect(await assetManager.getServerAsset('index.other.html').text(), '<html>Other</html>');
    });
  });
}

