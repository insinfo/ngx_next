// `ngx ngsw-config`: port of angular/packages/service-worker/cli (main.ts,
// filesystem.ts): generates `ngsw.json` from `ngsw-config.json` for a build
// output directory and, with `--worker`, compiles the service worker
// scripts (`ngsw-worker.js`, `safety-worker.js`) into it.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../service_worker/config/filesystem.dart';
import '../service_worker/config/generator.dart';
import '../service_worker/config/in.dart';
import '../service_worker/sha1.dart';
import 'serve/processes.dart' show runTool;
import 'serve/web_compiler.dart' show DartSdk, PackageConfig;

const String ngswUsage = '''
Usage: ngx ngsw-config <outputDir> [<config>] [<baseHref>] [options]

Generates <outputDir>/ngsw.json from the service worker configuration
<config> (default: ngsw-config.json); <baseHref> defaults to "/".
Paths are relative to the current directory.

Options:
  --worker          Also compile ngsw-worker.js and safety-worker.js into
                    <outputDir> (dart2js, -O2).
  --dart-sdk <dir>  The Dart SDK to compile the worker with (default: the
                    SDK running ngx).
  -h, --help        Show this help.
''';

/// Runs `ngx ngsw-config` with [args] (after the command name); returns the
/// exit code.
Future<int> runNgswConfig(List<String> args) async {
  final positional = <String>[];
  var compileWorker = false;
  String? dartSdk;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '-h' || '--help':
        stdout.write(ngswUsage);
        return 0;
      case '--worker':
        compileWorker = true;
      case '--dart-sdk':
        if (i + 1 >= args.length) {
          stderr.write('ngx ngsw-config: --dart-sdk needs a directory.\n\n$ngswUsage');
          return 64;
        }
        dartSdk = args[++i];
      default:
        if (arg.startsWith('-')) {
          stderr.write('ngx ngsw-config: unknown option "$arg".\n\n$ngswUsage');
          return 64;
        }
        positional.add(arg);
    }
  }
  if (positional.isEmpty || positional.length > 3) {
    stderr.write(ngswUsage);
    return 64;
  }

  final distDir = Directory(positional[0]).absolute;
  final configFile = File(positional.length > 1 ? positional[1] : 'ngsw-config.json').absolute;
  final baseHref = positional.length > 2 ? positional[2] : '/';
  if (!distDir.existsSync()) {
    stderr.writeln('ngx ngsw-config: output directory "${distDir.path}" does not exist.');
    return 66;
  }
  if (!configFile.existsSync()) {
    stderr.writeln('ngx ngsw-config: configuration "${configFile.path}" does not exist.');
    return 66;
  }

  try {
    final config = Config.fromJson(jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>);
    final filesystem = IoFilesystem(distDir.path);
    final control = await Generator(filesystem, baseHref).process(config);
    await filesystem.write('/ngsw.json', stringifyControl(control));
    stdout.writeln('ngx: wrote ${distDir.path}/ngsw.json');
  } on Object catch (e) {
    stderr.writeln('ngx ngsw-config: $e');
    return 1;
  }

  if (compileWorker) {
    try {
      final sdk = DartSdk.detect(override: dartSdk);
      for (final (entry, output) in const [
        ('ngsw_worker.dart', 'ngsw-worker.js'),
        ('safety_worker.dart', 'safety-worker.js'),
      ]) {
        await compileServiceWorker(sdk, entry, '${distDir.path}/$output');
        stdout.writeln('ngx: wrote ${distDir.path}/$output');
      }
    } on Object catch (e) {
      stderr.writeln('ngx ngsw-config: $e');
      return 1;
    }
  }
  return 0;
}

/// Compiles the worker entrypoint `package:ngx_next/src/service_worker/
/// worker/browser/<entry>` to [output] with dart2js.
///
/// The worker relies on caught `TypeError`s (as the TypeScript one does on
/// JavaScript exceptions), so it is compiled with `-O2` (`-O3`/`-O4` omit
/// type checks).
///
/// [packagesFile] is the package configuration of the application; by
/// default that of the current directory.
Future<void> compileServiceWorker(DartSdk sdk, String entry, String output, {File? packagesFile}) async {
  // The app's packages, else those ngx runs with (e.g. `dart pub global
  // activate`).
  packagesFile ??= findPackageConfig(Directory.current);
  if (packagesFile == null) {
    final own = await Isolate.packageConfig;
    if (own != null && own.isScheme('file') && File.fromUri(own).existsSync()) packagesFile = File.fromUri(own);
  }
  if (packagesFile == null) {
    throw StateError('no .dart_tool/package_config.json found from ${Directory.current.path}; run "dart pub get".');
  }
  final source = PackageConfig.load(packagesFile).resolve('ngx_next', 'src/service_worker/worker/browser/$entry');
  if (source == null || !File(source).existsSync()) {
    throw StateError('package:ngx_next is not a dependency of this package (${packagesFile.path}).');
  }
  final cmd = sdk.dart2jsCommand;
  final result = await runTool(cmd.first, [
    ...cmd.skip(1),
    '--libraries-spec=${sdk.librariesSpec}',
    '--packages=${packagesFile.path}',
    '-O2',
    '--no-source-maps',
    '-o',
    output,
    source,
  ]);
  // dart2js also writes `<output>.deps`, which is not served.
  final deps = File('$output.deps');
  if (deps.existsSync()) deps.deleteSync();
  if (result.exitCode != 0) {
    throw StateError('dart2js failed to compile $entry:\n${result.stdout}${result.stderr}'.trim());
  }
}

/// The `.dart_tool/package_config.json` of [dir] or of its closest ancestor
/// that has one.
File? findPackageConfig(Directory dir) {
  for (Directory? d = dir.absolute; d != null; d = d.parent.path == d.path ? null : d.parent) {
    final f = File('${d.path}/.dart_tool/package_config.json');
    if (f.existsSync()) return f;
  }
  return null;
}

/// A [Filesystem] over the directory [base] (Angular's `NodeFilesystem`).
class IoFilesystem implements Filesystem {
  IoFilesystem(String base) : _base = base.endsWith('/') ? base.substring(0, base.length - 1) : base;

  final String _base;

  /// Files first, then the files of each subdirectory (recursively), in
  /// name order (Node's `readdirSync` order on common file systems).
  @override
  Future<List<String>> list(String path) async {
    var dirPath = _canonical(path);
    if (dirPath.endsWith('/')) dirPath = dirPath.substring(0, dirPath.length - 1);
    final entries = Directory(dirPath).listSync(followLinks: true)..sort((a, b) => a.path.compareTo(b.path));
    final prefix = path.endsWith('/') ? path : '$path/';
    final files = <String>[];
    final subdirs = <String>[];
    for (final entry in entries) {
      final name = entry.path.substring(dirPath.length + 1).replaceAll(r'\', '/');
      (entry is Directory ? subdirs : files).add('$prefix$name');
    }
    for (final subdir in subdirs) {
      files.addAll(await list(subdir));
    }
    return files;
  }

  @override
  Future<String> read(String path) async => utf8.decode(await File(_canonical(path)).readAsBytes(), allowMalformed: true);

  @override
  Future<String> hash(String path) async => sha1Binary(await File(_canonical(path)).readAsBytes());

  @override
  Future<void> write(String path, String contents) => File(_canonical(path)).writeAsString(contents);

  String _canonical(String path) => '$_base${path.startsWith('/') ? path : '/$path'}';
}
