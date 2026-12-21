// `ngx build` with "browser": the application output, end to end (dart2js).
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

final String _ngx = p.join(Directory.current.path, 'bin', 'ngx.dart');

void main() {
  late Directory temp;
  late String root;

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<ProcessResult> ngx(List<String> args) =>
      Process.run(Platform.resolvedExecutable, [_ngx, 'build', '--root', root, ...args], workingDirectory: root);

  setUp(() {
    temp = Directory.systemTemp.createTempSync('ngx_application_build');
    root = p.join(temp.resolveSymbolicLinksSync(), 'my_app');
    write('pubspec.yaml', 'name: my_app\nenvironment:\n  sdk: ^3.6.0\n');
    write('web/main.dart', '''
import 'package:dep/dep.dart';
import 'lazy.dart' deferred as lazy;

Future<void> main() async {
  print(greeting());
  await lazy.loadLibrary();
  print(lazy.message());
}
''');
    write('web/lazy.dart', "String message() => 'lazy ' * 3;\n");
    write('web/index.html', '''
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>My app</title>
  <link rel="stylesheet" href="styles.css">
  <script defer src="main.dart.js"></script>
</head>
<body>
  <app-root></app-root>
</body>
</html>
''');
    write('web/styles.css', 'body { margin: 0 }\n');
    write('web/favicon.ico', 'icon');
    write('web/img/logo.svg', '<svg/>');
    write('../dep/lib/dep.dart', "String greeting() => 'hello';\n");
    write('../dep/LICENSE', 'Permission is hereby granted, free of charge, to any person obtaining a copy of this software');
    write('.dart_tool/package_config.json', jsonEncode({
      'configVersion': 2,
      'packages': [
        {'name': 'my_app', 'rootUri': '../', 'packageUri': 'lib/'},
        {'name': 'dep', 'rootUri': '../../dep/', 'packageUri': 'lib/'},
      ],
    }));
  });

  tearDown(() => temp.deleteSync(recursive: true));

  test('without "browser" (or with --codegen-only), only the generated files', () async {
    final plain = await ngx([]);
    expect(plain.exitCode, 0, reason: '${plain.stdout}${plain.stderr}');
    expect(plain.stdout, isNot(contains('Application bundle')));
    write('ngx.json', '{"browser": "web/main.dart"}');
    final codegen = await ngx(['--codegen-only']);
    expect(codegen.exitCode, 0, reason: '${codegen.stdout}${codegen.stderr}');
    expect(codegen.stdout, isNot(contains('Application bundle')));
    expect(Directory(p.join(root, 'dist')).existsSync(), isFalse);
  });

  test('with "browser": dist/<name>/browser, production by default', () async {
    write('ngx.json', '{"browser": "web/main.dart", "baseHref": "/app/"}');
    // A file of an earlier build, removed by deleteOutputPath.
    write('dist/my_app/stale.txt', 'stale');
    final r = await ngx(['--subresource-integrity']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('Initial chunk files'));
    expect(r.stdout, contains('Lazy chunk files'));
    expect(r.stdout, contains('Application bundle generation complete.'));
    expect(r.stdout, contains('Output location: ${p.join(root, 'dist', 'my_app')}'));

    final dist = p.join(root, 'dist', 'my_app');
    final files = [
      for (final f in Directory(dist).listSync(recursive: true))
        if (f is File) p.split(p.relative(f.path, from: dist)).join('/'),
    ]..sort();
    final main = files.singleWhere((f) => RegExp(r'^browser/main-[A-Z2-7]{8}\.js$').hasMatch(f));
    final chunk = files.singleWhere((f) => RegExp(r'^browser/chunk-[A-Z2-7]{8}\.js$').hasMatch(f));
    final styles = files.singleWhere((f) => RegExp(r'^browser/styles-[A-Z2-7]{8}\.css$').hasMatch(f));
    // production: optimized, hashed, no source maps, licenses.
    expect(files, unorderedEquals([
      '3rdpartylicenses.txt',
      'browser/favicon.ico',
      'browser/img/logo.svg',
      'browser/index.html',
      main,
      chunk,
      styles,
    ]));
    final js = File(p.join(dist, main)).readAsStringSync();
    expect(js, contains('deferredPartUris:["${chunk.substring('browser/'.length)}"]'));
    expect(js, isNot(contains('sourceMappingURL')));

    final html = File(p.join(dist, 'browser/index.html')).readAsStringSync();
    expect(html, contains('<head><base href="/app/"><script>(function(){var i={"${chunk.substring(8)}":"sha384-'));
    expect(
        html,
        contains('<link rel="stylesheet" href="${styles.substring(8)}" crossorigin="anonymous" integrity="sha384-'));
    // The critical CSS (production) cleans up `defer=""`, as the CLI does.
    expect(html, contains('<script defer src="${main.substring(8)}" crossorigin="anonymous" integrity="sha384-'));
    expect(html, contains('<style>body{margin:0}</style>'));
    expect(html, contains('media="print" data-beasties-media="all"'));
    expect(html, contains('<noscript><link rel="stylesheet" href="${styles.substring(8)}"'));
    expect(html, isNot(contains('main.dart.js')));

    final licenses = File(p.join(dist, '3rdpartylicenses.txt')).readAsStringSync();
    expect(licenses, contains('Package: dep\nLicense: "MIT"\n'));
    expect(licenses, contains('Package: Dart SDK\nLicense: "BSD-3-Clause"\n'));
    expect(licenses, isNot(contains('my_app')));
  });

  test('development: source maps, no hashes, no licenses; errors of options', () async {
    write('ngx.json', '{"browser": "web/main.dart", "outputPath": "out"}');
    final r = await ngx(['-c', 'development']);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final browser = p.join(root, 'out', 'browser');
    expect(File(p.join(browser, 'main.js')).existsSync(), isTrue);
    final map = jsonDecode(File(p.join(browser, 'main.js.map')).readAsStringSync()) as Map<String, Object?>;
    expect(map['file'], 'main.js');
    expect(map['sources'], contains('web/main.dart'));
    expect(map['debugId'], isA<String>());
    expect(File(p.join(browser, 'main.js')).readAsStringSync(), endsWith('//# sourceMappingURL=main.js.map\n'));
    expect(File(p.join(root, 'out', '3rdpartylicenses.txt')).existsSync(), isFalse);
    expect(File(p.join(browser, 'styles.css')).readAsStringSync(), 'body { margin: 0 }\n');
    expect(File(p.join(browser, 'index.html')).readAsStringSync(), contains('<script defer="" src="main.js"></script>'));

    final bad = await ngx(['--output-hashing', 'sometimes']);
    expect(bad.exitCode, 64);
    expect(bad.stderr, contains('"outputHashing" must be none, all, media or bundles'));
  });
}
