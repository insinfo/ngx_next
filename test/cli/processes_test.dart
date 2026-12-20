@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/serve/processes.dart';
import 'package:test/test.dart';

void main() {
  test('runTool decodes the output of Dart programs as UTF-8 on every platform', () async {
    final dir = Directory.systemTemp.createTempSync('ngx_processes_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final script = File('${dir.path}/main.dart')..writeAsStringSync('''
import 'dart:io';

void main() {
  stdout.write('après ✓');
  stderr.write('después');
}
''');
    final r = await runTool(Platform.resolvedExecutable, [script.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, 'après ✓');
    expect(r.stderr, 'después');
  });
}
