import 'dart:convert';
import 'dart:io';

/// Copies the fixture package `test/compiler/e2e/<name>` to a temp dir with
/// a package config that resolves `ngx_next` (and its dependencies) to this
/// package and `fixture` to the copy.
Directory setUpFixture(String name) {
  final root = Directory.current;
  final tmp = Directory.systemTemp.createTempSync('ngx_e2e_');
  final src = Directory('${root.path}/test/compiler/e2e/$name');
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    if (f.path.endsWith('.ngx.dart')) continue;
    final rel = f.path.substring(src.path.length + 1);
    File('${tmp.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(f.readAsStringSync());
  }
  final own = jsonDecode(File('${root.path}/.dart_tool/package_config.json').readAsStringSync()) as Map<String, Object?>;
  final configDir = Uri.directory('${root.path}/.dart_tool/');
  final packages = <Map<String, Object?>>[];
  for (final p in (own['packages']! as List<Object?>).cast<Map<String, Object?>>()) {
    final rootUri = configDir.resolve(p['rootUri']! as String);
    packages.add({...p, 'rootUri': rootUri.toString()});
  }
  packages.add({'name': 'fixture', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'});
  File('${tmp.path}/.dart_tool/package_config.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({'configVersion': 2, 'packages': packages}));
  return tmp;
}
