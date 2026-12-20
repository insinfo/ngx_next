// The browser preset of dart_test.yaml lists its files: a test that only
// runs in a browser and is not listed would never run, silently.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/paths.dart';
import 'package:test/test.dart';

/// The annotations of the library: what precedes its first directive or
/// import (a test may have `@TestOn` in a string).
String header(String source) => source.split(RegExp(r'^(?:library|import)\b', multiLine: true)).first;

void main() {
  test('every browser test is in the browser preset', () {
    final listed = [
      for (final m in RegExp(r'^ +- (test/\S+)\s*$', multiLine: true).allMatches(File('dart_test.yaml').readAsStringSync()))
        m[1]!,
    ];
    expect(listed, isNotEmpty);
    final browserOnly = RegExp(r'''^@TestOn\(['"](?:browser|chrome|js|dart2js|dart2wasm)\b''', multiLine: true);
    final missing = [
      for (final file in Directory('test').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('_test.dart') && browserOnly.hasMatch(header(file.readAsStringSync())))
          if (toPosixPath(file.path) case final path when !listed.any((l) => path == l || path.startsWith('$l/'))) path,
    ];
    expect(missing, isEmpty, reason: 'Add them to the paths of the browser preset in dart_test.yaml.');
    for (final path in listed) {
      expect(FileSystemEntity.typeSync(path), isNot(FileSystemEntityType.notFound), reason: path);
    }
  });
}
