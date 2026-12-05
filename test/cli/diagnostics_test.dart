import 'package:ngx_next/src/cli/serve/diagnostics.dart';
import 'package:test/test.dart';

void main() {
  group('parseCfeDiagnostics', () {
    test('frontend_server / DDC / dart2wasm format', () {
      const out = '''
lib/greet.dart:1:33: Error: Expected an identifier, but got ';'.
Try inserting an identifier before ';'.
String greet(String n) => 'x' + ;
                                ^
web/main.dart:4:3: Warning: Operand of null-aware operation '!' has type 'int' which excludes null.
  x!;
  ^
''';
      final d = parseCfeDiagnostics(out, source: 'ddc');
      expect(d, hasLength(2));
      expect(d[0].severity, Severity.error);
      expect(d[0].file, 'lib/greet.dart');
      expect(d[0].line, 1);
      expect(d[0].column, 33);
      expect(d[0].message, "Expected an identifier, but got ';'.");
      expect(d[0].context, startsWith("Try inserting an identifier before ';'.\nString greet"));
      expect(d[0].format(withContext: false), "lib/greet.dart:1:33: error: Expected an identifier, but got ';'.");
      expect(d[1].severity, Severity.warning);
      expect(d[1].location, 'web/main.dart:4:3');
    });

    test('dart2js format (location on its own line)', () {
      const out = '''
lib/greet.dart:1:33:
Error: Expected an identifier, but got ';'.
String greet(String n) => 'x' + ;
                                ^
Error: Compilation failed.
''';
      final d = parseCfeDiagnostics(out, source: 'dart2js');
      expect(d, hasLength(1));
      expect(d.single.location, 'lib/greet.dart:1:33');
      expect(d.single.source, 'dart2js');
      expect(d.single.context, contains('^'));
    });

    test('Context entries attach to the previous diagnostic', () {
      const out = '''
lib/a.dart:3:7: Error: 'x' is already declared in this scope.
  int x = 2;
      ^
lib/a.dart:2:7: Context: Previous declaration of 'x'.
  int x = 1;
      ^
''';
      final d = parseCfeDiagnostics(out, source: 'ddc');
      expect(d, hasLength(1));
      expect(d.single.context, contains("lib/a.dart:2:7: Context: Previous declaration of 'x'."));
    });

    test('absolute paths are made relative to the root', () {
      final d = parseCfeDiagnostics('/work/app/lib/a.dart:2:1: Error: Boom.\n', source: 'ssr', root: '/work/app');
      expect(d.single.file, 'lib/a.dart');
    });

    test('ignores progress output', () {
      expect(parseCfeDiagnostics('Compiled 12,866,123 input bytes to 130,737 characters JavaScript in 0.84 seconds\n', source: 'dart2js'), isEmpty);
    });

    test('JSON round trip', () {
      final d = parseCfeDiagnostics('lib/a.dart:2:1: Error: Boom.\nctx\n', source: 'ddc').single;
      final back = Diagnostic.fromJson(d.toJson());
      expect(back.format(), d.format());
    });
  });

  group('ngx diagnostics', () {
    test('NgxDiagnostic.toString() lines', () {
      final d = parseNgxDiagnosticLine("/p/lib/app.dart:12:9: error NG8001: 'x-y' is not a known element", root: '/p')!;
      expect(d.source, 'ngx');
      expect(d.code, 'NG8001');
      expect(d.location, 'lib/app.dart:12:9');
      expect(d.message, "'x-y' is not a known element");
      final w = parseNgxDiagnosticLine('lib/app.dart:1:1: warning: something')!;
      expect(w.severity, Severity.warning);
      expect(w.code, isNull);
    });

    test('parseNgxOutput keeps extra lines as context', () {
      final d = parseNgxOutput('lib/a.dart:1:2: error: Bad template\n  <div>\n  ^\nlib/b.dart:3:4: warning: Meh\n');
      expect(d, hasLength(2));
      expect(d[0].context, '  <div>\n  ^');
      expect(d[1].severity, Severity.warning);
    });
  });
}
