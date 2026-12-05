// Compiles test/devtools/fixture with the ngx builder and runs its checks
// (bin/checks.dart, a package:test suite) in a separate Dart process: the
// debug utilities and the DevTools backend are exercised against real
// compiler output (ClassDebugInfo accessors, outputListener, directive defs).
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

Directory _setUpFixture(String path) {
  final root = Directory.current;
  final tmp = Directory.systemTemp.createTempSync('ngx_devtools_');
  final src = Directory('${root.path}/$path');
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    if (f.path.endsWith('.ngx.dart')) continue;
    final rel = f.path.substring(src.path.length + 1);
    File('${tmp.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(f.readAsStringSync());
  }
  final own = jsonDecode(File('${root.path}/.dart_tool/package_config.json').readAsStringSync()) as Map<String, Object?>;
  final configDir = Uri.directory('${root.path}/.dart_tool/');
  final packages = [
    for (final p in (own['packages']! as List<Object?>).cast<Map<String, Object?>>())
      {...p, 'rootUri': configDir.resolve(p['rootUri']! as String).toString()},
    {'name': 'fixture', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'},
  ];
  File('${tmp.path}/.dart_tool/package_config.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({'configVersion': 2, 'packages': packages}));
  return tmp;
}

void main() {
  late Directory dir;

  setUpAll(() {
    dir = _setUpFixture('test/devtools/fixture');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  test('debug utilities and DevTools backend on compiled components', () async {
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/checks.dart'], workingDirectory: dir.path);
    final out = '${run.stdout}\n${run.stderr}';
    expect(run.exitCode, 0, reason: out);
    expect(out, contains('All tests passed!'));
  });
}
