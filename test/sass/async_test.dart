// The asynchronous API of the Dart Sass port: AsyncImporter, AsyncCallable
// and the *Async compile functions.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:ngx_next/src/sass/sass.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

/// An importer whose results arrive asynchronously, like a network or
/// dev-server backed importer.
class DelayedImporter extends AsyncImporter {
  final Map<String, String> files;
  final canonicalized = <Uri>[];
  DelayedImporter(this.files);

  @override
  Future<Uri?> canonicalize(Uri url) async {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (url.scheme != 'remote') return null;
    canonicalized.add(url);
    return files.containsKey(url.path) ? url : null;
  }

  @override
  Future<ImporterResult?> load(Uri url) async {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    return ImporterResult(files[url.path]!, syntax: Syntax.scss);
  }
}

void main() {
  var importer = DelayedImporter({
    'colors': r'$brand: rebeccapurple; .colors { a: b }',
    'mixins': r'@mixin m { m: fetched(); }',
  });

  var fetched = AsyncCallable.function('fetched', '', (_) async {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    return SassString('async-value', quotes: false);
  });

  test('compileStringToResultAsync with an AsyncImporter and AsyncCallable',
      () async {
    var result = await compileStringToResultAsync('''
@use "remote:colors";
@use "remote:mixins";
a { c: colors.\$brand; @include mixins.m; d: fetched(); }
''', importers: [importer], functions: [fetched]);
    expect(result.css, '.colors {\n  a: b;\n}\n\n'
        'a {\n  c: rebeccapurple;\n  m: async-value;\n  d: async-value;\n}');
    expect(result.loadedUrls,
        unorderedEquals([Uri.parse('remote:colors'), Uri.parse('remote:mixins')]));
  });

  test('synchronous Importers and Callables work with the async API', () async {
    var result = await compileStringToResultAsync('a { b: sync(2) }',
        functions: [
          Callable.function(
              'sync', r'$n', (args) => SassNumber(args[0].assertNumber().value * 3)),
        ],
        style: OutputStyle.compressed);
    expect(result.css, 'a{b:6}');
  });

  test('compileToResultAsync and compileAsync read files', () async {
    var tmp = Directory.systemTemp.createTempSync('ngx_sass_async_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    var root = tmp.resolveSymbolicLinksSync();
    File(p.join(root, '_part.scss')).writeAsStringSync('.part { x: y }');
    var main = File(p.join(root, 'main.scss'))
      ..writeAsStringSync('@use "part"; @use "remote:colors";');
    var result =
        await compileToResultAsync(main.path, importers: [importer]);
    expect(result.css, '.part {\n  x: y;\n}\n\n.colors {\n  a: b;\n}');
    expect(result.loadedUrls, hasLength(3));
    // The String-returning variants are deprecated upstream but still part of
    // the API.
    // ignore: deprecated_member_use_from_same_package
    expect(await compileAsync(main.path, importers: [importer]), result.css);
    // ignore: deprecated_member_use_from_same_package
    expect(await compileStringAsync('a {b: c}'), 'a {\n  b: c;\n}');
  });

  test('errors from async callables are reported with a span', () async {
    var failing = AsyncCallable.function('boom', r'$x', (args) async {
      await Future<void>.delayed(Duration.zero);
      throw SassScriptException('nope');
    });
    await expectLater(
        compileStringToResultAsync('a {\n  b: boom(1);\n}', functions: [failing]),
        throwsA(isA<SassException>()
            .having((e) => e.message, 'message', 'nope')
            .having((e) => e.span.start.line, 'line', 1)));
  });

  test('the sync API rejects async importers at the type level', () {
    // compileStringToResult only accepts Importer; an AsyncImporter can only
    // be used with the *Async functions.
    expect(importer, isNot(isA<Importer>()));
  });
}
