import 'package:ngx_next/src/cli/serve/client_script.dart';
import 'package:ngx_next/src/cli/serve/dart2js_compiler.dart';
import 'package:ngx_next/src/cli/serve/mime.dart';
import 'package:ngx_next/src/cli/serve/options.dart';
import 'package:ngx_next/src/cli/serve/watcher.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:test/test.dart';

void main() {
  group('ServeOptions', () {
    test('defaults', () {
      final o = ServeOptions.parse([]);
      expect(o.port, isNull);
      expect(o.host, isNull);
      expect(o.webDir, 'web');
      expect(o.entry, isNull);
      expect(o.compiler, WebCompilerKind.ddc);
      expect(o.open, isNull);
      expect(o.ssl, isNull);
    });

    test('style configurations and flags', () {
      final o = ServeOptions.parse(['-c', 'production,local', '--configuration=extra', '--optimization', '--no-source-map']);
      expect(o.configurations, ['production,local', 'extra']);
      expect(o.optimization, isTrue);
      expect(o.sourceMap, isFalse);
      final d = ServeOptions.parse([]);
      expect(d.configurations, isEmpty);
      expect(d.optimization, isNull);
      expect(d.sourceMap, isNull);
      expect(ServeOptions.parse(['--no-optimization', '--source-map']).optimization, isFalse);
    });

    test('all options, both spellings', () {
      final o = ServeOptions.parse([
        '--root', 'app', '--port=0', '--host', '0.0.0.0', '--web-dir', 'www', '--entry', 'www/app.dart',
        '--ssr', 'bin/server.dart', '--compiler', 'dart2js', '-O2', '--open', '--dart-sdk=/sdk', '-v',
      ]);
      expect(o.root, 'app');
      expect(o.port, 0);
      expect(o.host, '0.0.0.0');
      expect(o.webDir, 'www');
      expect(o.entry, 'www/app.dart');
      expect(o.ssr, 'bin/server.dart');
      expect(o.compiler, WebCompilerKind.dart2js);
      expect(o.optimizationLevel, 2);
      expect(o.open, isTrue);
      expect(o.dartSdk, '/sdk');
      expect(o.verbose, isTrue);
      expect(o.noSsr, isFalse);
      expect(ServeOptions.parse(['--no-ssr']).noSsr, isTrue);
      expect(ServeOptions.parse(['-O', '0']).optimizationLevel, 0);
      expect(ServeOptions.parse(['--compiler=wasm']).compiler, WebCompilerKind.dart2wasm);
      final forge = ServeOptions.parse(['--compiler', 'dartforge', '--dartforge=/bin/dartforge']);
      expect(forge.compiler, WebCompilerKind.dartforge);
      expect(forge.dartforge, '/bin/dartforge');
    });

    test('proxy and TLS options', () {
      final o = ServeOptions.parse(['--proxy-config', 'proxy.conf.json', '--ssl', '--ssl-cert=c.pem', '--ssl-key', 'k.pem']);
      expect(o.proxyConfig, 'proxy.conf.json');
      expect(o.ssl, isTrue);
      expect(o.sslCert, 'c.pem');
      expect(o.sslKey, 'k.pem');
      expect(ServeOptions.parse(['--no-ssl']).ssl, isFalse);
      expect(ServeOptions.parse(['--ssl=false']).ssl, isFalse);
    });

    test('errors', () {
      expect(() => ServeOptions.parse(['--port', 'x']), throwsA(isA<UsageException>()));
      expect(() => ServeOptions.parse(['--port']), throwsA(isA<UsageException>()));
      expect(() => ServeOptions.parse(['--compiler', 'tsc']), throwsA(isA<UsageException>()));
      expect(() => ServeOptions.parse(['-O9']), throwsA(isA<UsageException>()));
      expect(() => ServeOptions.parse(['--nope']), throwsA(isA<UsageException>()));
    });
  });

  group('injectDevClient', () {
    test('before </head>, after <body>, or first', () {
      expect(injectDevClient('<html><HEAD></HEAD></html>', 'b1'),
          '<html><HEAD><script src="/__ngx/client.js?b=b1" async></script></HEAD></html>');
      expect(injectDevClient('<body class="x"><p></p>', 'b1'),
          '<body class="x"><script src="/__ngx/client.js?b=b1" async></script><p></p>');
      expect(injectDevClient('<p></p>', 'b1'), '<script src="/__ngx/client.js?b=b1" async></script><p></p>');
    });

    test('is idempotent', () {
      final once = injectDevClient('<head></head>', 'b');
      expect(injectDevClient(once, 'b'), once);
    });
  });

  test('contentTypeFor', () {
    expect(contentTypeFor('/a/b.wasm'), 'application/wasm');
    expect(contentTypeFor('/x.JS'), startsWith('text/javascript'));
    expect(contentTypeFor('/dir.v1/file'), 'application/octet-stream');
    expect(contentTypeFor(r'C:\app\web.v1\file'), 'application/octet-stream');
    expect(contentTypeFor(r'C:\app\web\styles.css'), startsWith('text/css'));
  });

  test('SourceWatcher.isRelevant', () {
    expect(SourceWatcher.isRelevant('src/app.dart'), isTrue);
    expect(SourceWatcher.isRelevant('src/app.ngx.dart'), isFalse);
    expect(SourceWatcher.isRelevant('src/.app.dart.swp'), isFalse);
    expect(SourceWatcher.isRelevant('src/app.dart~'), isFalse);
    expect(SourceWatcher.isRelevant('.cache/x.dart'), isFalse);
    expect(SourceWatcher.isRelevant('a/.hidden/x.dart'), isFalse);
    expect(SourceWatcher.isRelevant('4913'), isFalse);
    // Windows: backslashes separate segments too.
    expect(SourceWatcher.isRelevant(r'src\app.dart', windows: true), isTrue);
    expect(SourceWatcher.isRelevant(r'src\app.ngx.dart', windows: true), isFalse);
    expect(SourceWatcher.isRelevant(r'src\.app.dart.swp', windows: true), isFalse);
    expect(SourceWatcher.isRelevant(r'a\.hidden\x.dart', windows: true), isFalse);
    expect(SourceWatcher.isRelevant(r'.cache\x.dart', windows: true), isFalse);
    expect(SourceWatcher.isRelevant(r'a/.hidden\x.dart', windows: true), isFalse);
    expect(SourceWatcher.isRelevant(r'a\.hidden\x.dart', windows: false), isTrue, reason: 'a file name on POSIX');
  });

  test('quoteBatchArg', () {
    expect(quoteBatchArg('-O1'), '-O1');
    expect(quoteBatchArg('/a b/c.dart'), '"/a b/c.dart"');
    expect(quoteBatchArg(r'say "hi"\'), r'"say \"hi\"\\"');
  });

  test('fnv1a64 is stable', () {
    expect(fnv1a64(''), 'cbf29ce484222325');
    expect(fnv1a64('a'), 'af63dc4c8601ec8c');
  });

  test('-D defines constants', () {
    expect(ServeOptions.parse(['-Da=1', '-D', 'b=x=y', '--define=c=']).environment, {'a': '1', 'b': 'x=y', 'c': ''});
    expect(() => ServeOptions.parse(['-Da']), throwsA(isA<UsageException>()));
  });
}
