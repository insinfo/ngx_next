import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';
import 'package:test/test.dart';

void main() {
  group('directives', () {
    test('imports with prefix, deferred, show and hide', () {
      final lib = scanDartLibrary(r'''
import 'package:ngx_next/core.dart';
import 'package:a/a.dart' as a show A, B hide C;
import 'b.dart' deferred as b;
import "c.dart" hide X, Y;
''');
      expect(lib.errors, isEmpty);
      final d = lib.directives;
      expect(d, hasLength(4));
      expect(d[0].kind, DartDirectiveKind.import);
      expect(d[0].uri, 'package:ngx_next/core.dart');
      expect(d[1].prefix, 'a');
      expect(d[1].show, ['A', 'B']);
      expect(d[1].hide, ['C']);
      expect(d[2].deferred, isTrue);
      expect(d[2].prefix, 'b');
      expect(d[3].hide, ['X', 'Y']);
      expect(lib.importPrefixes, {'a', 'b'});
    });

    test('exports and configurable imports', () {
      final lib = scanDartLibrary(r'''
export 'src/a.dart' show a;
import 'stub.dart'
    if (dart.library.io) 'io.dart'
    if (dart.library.js_interop) 'web.dart';
export 'x.dart' if (dart.library.ffi == 'true') 'y.dart';
''');
      expect(lib.errors, isEmpty);
      expect(lib.exports.map((e) => e.uri), ['src/a.dart', 'x.dart']);
      final imp = lib.imports.single;
      expect(imp.configurations.map((c) => c.name),
          ['dart.library.io', 'dart.library.js_interop']);
      expect(imp.configurations[1].uri, 'web.dart');
      expect(lib.exports.last.configurations.single.value, 'true');
    });

    test('library, part and part of (uri and name forms)', () {
      final lib = scanDartLibrary(r'''
@TestOn('vm')
library my.lib.name;
part 'src/part1.dart';
part "src/part2.dart";
''');
      expect(lib.libraryName, 'my.lib.name');
      expect(lib.directives.first.annotations.single.name, 'TestOn');
      expect(lib.parts.map((p) => p.uri), ['src/part1.dart', 'src/part2.dart']);

      final p1 = scanDartLibrary("part of '../lib.dart';");
      expect(p1.partOf!.uri, '../lib.dart');
      expect(p1.partOf!.isNameReference, isFalse);
      final p2 = scanDartLibrary('part of a.b.c;');
      expect(p2.partOf!.uri, 'a.b.c');
      expect(p2.partOf!.isNameReference, isTrue);
    });

    test('unnamed library directive', () {
      final lib = scanDartLibrary('/// Docs.\nlibrary;\nclass A {}');
      expect(lib.errors, isEmpty);
      expect(lib.libraryName, isNull);
      expect(lib.directives.single.kind, DartDirectiveKind.library);
      expect(lib.classes.single.name, 'A');
    });

    test('directive offsets', () {
      const src = "import 'a.dart';\nexport 'b.dart';";
      final lib = scanDartLibrary(src);
      final e = lib.directives[1];
      expect(src.substring(e.offset, e.end), "export 'b.dart';");
    });

    test('import prefixes resolve annotation prefixes', () {
      final lib = scanDartLibrary(r'''
import 'package:ngx_next/core.dart' as core;
@core.Component(selector: 'x')
class A {}
''');
      final a = lib.classes.single.annotations.single;
      expect(a.prefix, 'core');
      expect(a.name, 'Component');
      expect(a.constructorName, isNull);
    });
  });
}
