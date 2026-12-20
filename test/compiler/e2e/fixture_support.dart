import 'dart:convert';
import 'dart:io';

/// Copies the fixture package `test/compiler/e2e/<name>` to a temp dir with
/// a package config that resolves `ngx_next` (and its dependencies) to this
/// package and `fixture` to the copy.
Directory setUpFixture(String name) {
  final root = Directory.current;
  final src = Directory('${root.path}/test/compiler/e2e/$name');
  return setUpPackage({
    for (final f in src.listSync(recursive: true).whereType<File>())
      if (!f.path.endsWith('.ngx.dart')) f.path.substring(src.path.length + 1): f.readAsStringSync(),
  });
}

/// Writes a `fixture` package made of [files] (relative path → content) to
/// a temp dir, resolving `ngx_next` to this package.
Directory setUpPackage(Map<String, String> files) {
  final root = Directory.current;
  final tmp = Directory.systemTemp.createTempSync('ngx_e2e_');
  files.forEach((rel, content) {
    File('${tmp.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  });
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

/// Deletes [directory], which processes that were told to stop may still use:
/// Windows refuses until the last one is gone.
Future<void> deleteUsedDirectory(Directory directory) async {
  final elapsed = Stopwatch()..start();
  while (true) {
    try {
      return directory.deleteSync(recursive: true);
    } on FileSystemException {
      if (!Platform.isWindows || elapsed.elapsed > const Duration(seconds: 20)) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
