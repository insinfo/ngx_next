// The service worker of the application output: port of the Angular CLI's
// `augmentAppWithServiceWorkerEsbuild` and `ResultFilesystem`
// (angular-cli/packages/angular/build/src/utils/service-worker.ts,
// @angular/build 22.3.0), with the generator of `ngsw.json` and the service
// worker of ngx_next (lib/src/service_worker/, compiled with dart2js).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The CLI copies `ngsw-worker.js` and `safety-worker.js` of
// @angular/service-worker, the latter also as `worker-basic.min.js`. The
// scripts of ngx_next are compiled once per SDK and service worker sources,
// in `.dart_tool/ngx/ngsw/<key>/`.
import 'dart:convert';
import 'dart:io';

import '../../service_worker/config/filesystem.dart';
import '../../service_worker/config/generator.dart';
import '../../service_worker/config/in.dart';
import '../../service_worker/sha1.dart';
import '../../third_party/path/path.dart' as p;
import '../ngsw.dart' show compileServiceWorker;
import '../serve/web_compiler.dart' show DartSdk, PackageConfig, fnv1a64;
import 'assets.dart' show AssetFile;
import 'dart2js_output.dart' show OutputFile;

/// The files of the output, for the generator of `ngsw.json`: those of the
/// build and the assets, by their URL path from the root of the output.
class ResultFilesystem implements Filesystem {
  ResultFilesystem(List<OutputFile> files, List<AssetFile> assets) {
    for (final f in files) {
      _readers['/${f.path}'] = () => f.bytes;
    }
    for (final a in assets) {
      _readers['/${a.destination}'] = () => File(a.source).readAsBytesSync();
    }
  }

  final Map<String, List<int> Function()> _readers = {};

  @override
  Future<List<String>> list(String dir) async {
    if (dir != '/') throw StateError('Serviceworker manifest generator should only list files from root.');
    return [..._readers.keys];
  }

  @override
  Future<String> read(String file) async => utf8.decode(_reader(file)(), allowMalformed: true);

  @override
  Future<String> hash(String file) async => sha1Binary(_reader(file)());

  @override
  Future<void> write(String file, String contents) =>
      throw StateError('Serviceworker manifest generator should not attempted to write.');

  List<int> Function() _reader(String file) => _readers[file] ?? (throw StateError('File does not exist.'));
}

/// The `ngsw.json` of the output [files] and [assets], from the
/// configuration [configPath], for the page [indexHtml] under [baseHref].
/// Throws a [StateError] with the CLI's message when the configuration does
/// not exist.
Future<String> generateServiceWorkerManifest(
    {required String root,
    required String configPath,
    required String baseHref,
    String? indexHtml,
    required List<OutputFile> files,
    required List<AssetFile> assets}) async {
  final file = File(configPath);
  if (!file.existsSync()) {
    throw StateError(
        'Service worker configuration file "${p.split(p.relative(configPath, from: root)).join('/')}" could not be found.');
  }
  final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  if (indexHtml != null) json['index'] = indexHtml;
  final control = await Generator(ResultFilesystem(files, assets), baseHref).process(Config.fromJson(json));
  return stringifyControl(control);
}

/// The scripts of the service worker (`ngsw-worker.js`, `safety-worker.js`
/// and its copy `worker-basic.min.js`), compiled if the cache does not have
/// them for this SDK and these sources.
Future<List<OutputFile>> serviceWorkerScripts(
    {required String root, required DartSdk sdk, required PackageConfig packages, required File packagesFile}) async {
  final sources = packages.resolve('ngx_next', 'src/service_worker');
  if (sources == null || !Directory(sources).existsSync()) {
    throw StateError('package:ngx_next is not a dependency of this package (${packagesFile.path}).');
  }
  final key = StringBuffer(sdk.version);
  final entries = Directory(sources).listSync(recursive: true).whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in entries) {
    key
      ..write(p.relative(f.path, from: sources))
      ..write(f.readAsStringSync());
  }
  final dir = p.join(root, '.dart_tool', 'ngx', 'ngsw', fnv1a64('$key'));
  for (final (entry, output) in const [
    ('ngsw_worker.dart', 'ngsw-worker.js'),
    ('safety_worker.dart', 'safety-worker.js'),
  ]) {
    final target = p.join(dir, output);
    if (File(target).existsSync()) continue;
    Directory(dir).createSync(recursive: true);
    await compileServiceWorker(sdk, entry, '$target.tmp', packagesFile: packagesFile);
    File('$target.tmp').renameSync(target);
  }
  final worker = File(p.join(dir, 'ngsw-worker.js')).readAsBytesSync();
  final safety = File(p.join(dir, 'safety-worker.js')).readAsBytesSync();
  return [
    OutputFile('ngsw-worker.js', worker),
    OutputFile('worker-basic.min.js', safety),
    OutputFile('safety-worker.js', safety),
  ];
}
