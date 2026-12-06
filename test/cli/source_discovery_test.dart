// The sources `ngx build` compiles (Program.discoverSources): the Dart files
// of the package's source directories, without hidden directories nor the
// packages nested in them.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/compiler/ngx/program.dart';
import 'package:test/test.dart';

void main() {
  test('skips hidden directories and nested packages', () {
    final root = Directory.systemTemp.createTempSync('ngx_sources_');
    addTearDown(() => root.deleteSync(recursive: true));
    for (final path in [
      'lib/a.dart',
      'lib/a.ngx.dart',
      'lib/src/b.dart',
      'lib/.hidden/c.dart',
      'test/a_test.dart',
      'example/pubspec.yaml',
      'example/lib/e.dart',
      'example/.dart_tool/d.dart',
      'web/nested/pubspec.yaml',
      'web/nested/lib/n.dart',
      'web/main.dart',
    ]) {
      File('${root.path}/$path').createSync(recursive: true);
    }
    final sources = [
      for (final f in Program.discoverSources(root)) f.path.substring(root.path.length + 1).replaceAll(r'\', '/'),
    ];
    expect(sources, ['lib/a.dart', 'lib/src/b.dart', 'test/a_test.dart', 'web/main.dart']);
  });
}
