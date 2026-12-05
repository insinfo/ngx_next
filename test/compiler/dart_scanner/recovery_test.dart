import 'dart:io';
import 'dart:math';

import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';
import 'package:test/test.dart';

const _sample = r'''
import 'package:ngx_next/core.dart' as ng;

/// Docs.
@ng.Component(
  selector: 'my-app',
  template: """<div *ngIf="show">{{ title }}</div>""",
  directives: [ng.NgIf],
  changeDetection: ng.ChangeDetectionStrategy.onPush,
)
class AppComponent implements OnInit {
  final title = input<String>('Hello ${'world'}');
  final svc = ng.inject(Service);
  @ng.Input('x') late final int x;
  AppComponent(@ng.Optional() this._log, {required int y}) : _y = y;
  @ng.HostListener('click', [r'$event'])
  void onClick(Object? e) { if (e case int v when v > 1) print('}'); }
  int get y => _y;
}

enum Mode { a, b(1), c.named(); const Mode([int x = 0]); const Mode.named() : this(); }
''';

void main() {
  group('tolerance and recovery', () {
    test('empty input and comment-only input', () {
      expect(scanDartLibrary('').classes, isEmpty);
      final lib = scanDartLibrary('// nothing\n/* here */\n/// doc');
      expect(lib.errors, isEmpty);
      expect(lib.classes, isEmpty);
    });

    test('garbage at top level is skipped up to the next declaration', () {
      final lib = scanDartLibrary(r'''
this is not dart at all ;
+ - * / ;
@Component(selector: 'a')
class A {}
''');
      expect(lib.errors, isNotEmpty);
      expect(lib.classes.single.name, 'A');
      expect(lib.classes.single.annotations.single.name, 'Component');
    });

    test('broken member does not lose the following members', () {
      final lib = scanDartLibrary(r'''
class A {
  int x = 1;
  foo bar baz qux;
  int = ;
  void ok() {}
  final y = 2;
}
class B {}
''');
      expect(lib.errors, isNotEmpty);
      final a = lib.classes.first;
      expect(a.fields.map((f) => f.name), containsAll(['x', 'y']));
      expect(a.methods.map((m) => m.name), contains('ok'));
      expect(lib.classes.map((c) => c.name), ['A', 'B']);
    });

    test('missing semicolon after a field', () {
      final lib = scanDartLibrary(r'''
class A {
  int x = 1
  void after() {}
}
class B {}
''');
      expect(lib.errors, isNotEmpty);
      expect(lib.classes.map((c) => c.name), ['A', 'B']);
    });

    test('unterminated string inside a class does not throw', () {
      final lib = scanDartLibrary("class A {\n  var s = 'abc;\n  int y = 0;\n}"
          '\nclass B {}');
      expect(lib.errors, isNotEmpty);
      expect(lib.classes.map((c) => c.name), containsAll(['A', 'B']));
    });

    test('unclosed class body at EOF', () {
      final lib = scanDartLibrary('class A {\n  int x = 0;\n  void f() {}\n');
      expect(lib.errors, isNotEmpty);
      final a = lib.classes.single;
      expect(a.fields.single.name, 'x');
      expect(a.methods.single.name, 'f');
    });

    test('stray closing braces and dangling metadata', () {
      final lib = scanDartLibrary('} ) ]\nclass A {}\n@Foo()');
      expect(lib.errors, isNotEmpty);
      expect(lib.classes.single.name, 'A');
    });

    test('unknown syntax in annotation arguments becomes RawExpr', () {
      final lib = scanDartLibrary(r'''
@X(a: switch (y) { 1 => 'a', _ => 'b' }, b: x is int ? 1 : 2, c: !flag)
class A {}
''');
      expect(lib.errors, isEmpty);
      final a = lib.classes.single.annotations.single;
      expect(a['a'], isA<RawExpr>());
      expect(a['b'], isA<RawExpr>());
      expect((a['c'] as RawExpr).source, '!flag');
    });

    test('never throws on any truncation of a valid file', () {
      expect(scanDartLibrary(_sample).errors, isEmpty);
      for (var i = 0; i <= _sample.length; i++) {
        final lib = scanDartLibrary(_sample.substring(0, i));
        expect(lib, isNotNull);
      }
    });

    test('never throws on random mutations', () {
      final rnd = Random(42);
      const alphabet = '{}()[]<>\'"\$;,.=@/*\n abc';
      for (var n = 0; n < 2000; n++) {
        final b = StringBuffer(_sample);
        var s = b.toString();
        for (var k = 0; k < 3; k++) {
          final p = rnd.nextInt(s.length);
          final op = rnd.nextInt(3);
          if (op == 0) {
            s = s.substring(0, p) + s.substring(p + 1);
          } else {
            final ch = alphabet[rnd.nextInt(alphabet.length)];
            s = s.substring(0, p) + ch + s.substring(op == 1 ? p : p + 1);
          }
        }
        scanDartLibrary(s);
      }
    });

    test('dense token streams at array-capacity boundaries', () {
      for (var n = 0; n < 300; n++) {
        for (final unit in [';', '(', ')', '@', 'a.', 'A(', 'x<', 'class ']) {
          scanDartLibrary(unit * n);
          scanDartLibrary('class A { ${unit * n}');
        }
      }
    });

    test('errors carry source locations', () {
      const src = 'class A {\n  foo bar baz;\n}';
      final e = scanDartLibrary(src).errors.first;
      expect(e.offset, greaterThan(0));
      expect(e.end, greaterThanOrEqualTo(e.offset));
      expect(src.substring(e.offset, e.end), isNotEmpty);
    });
  });

  group('real-world corpus', () {
    test('every file of the Dart SDK lib/ scans without errors', () {
      final sdk = File(Platform.resolvedExecutable).parent.parent.path;
      final dir = Directory('$sdk/lib');
      if (!dir.existsSync()) {
        markTestSkipped('SDK sources not found');
        return;
      }
      var files = 0;
      var classes = 0;
      final failures = <String>[];
      for (final f in dir.listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        files++;
        final lib = scanDartLibrary(f.readAsStringSync(), uri: f.path);
        classes += lib.classes.length;
        if (lib.errors.isNotEmpty) {
          failures.add('${f.path}: ${lib.errors.first}');
        }
      }
      expect(failures, isEmpty);
      expect(files, greaterThan(100));
      expect(classes, greaterThan(1000));
    });

    test('this package\'s own scanner sources scan cleanly', () {
      final dir = Directory('lib/src/compiler/dart_scanner');
      for (final f in dir.listSync()) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final lib = scanDartLibrary(f.readAsStringSync());
        expect(lib.errors, isEmpty, reason: f.path);
      }
      final parser = scanDartLibrary(
          File('lib/src/compiler/dart_scanner/parser.dart').readAsStringSync());
      expect(parser.classNamed('DartParser')!.methods.length, greaterThan(30));
    });
  });
}
