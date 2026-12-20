// The Dart SDK the language service reads the types of `dart:` libraries from.
import 'dart:io';

import 'package:ngx_next/src/cli/paths.dart';
import 'package:ngx_next/src/language_server/options.dart';
import 'package:ngx_next/src/language_service/types.dart';
import 'package:test/test.dart';

void main() {
  late String root;
  final dart = Platform.isWindows ? 'dart.exe' : 'dart';

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('ngx_sdk_');
    root = dir.resolveSymbolicLinksSync();
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  String file(String path) => (File(joinPath(root, path))..createSync(recursive: true)).path;

  /// A Dart SDK in [path].
  String sdk(String path) {
    file('$path/lib/libraries.json');
    file('$path/bin/$dart');
    return joinPath(root, path);
  }

  String? locate({String? explicit, String? executable, Map<String, String> environment = const {}}) {
    final found = SdkLibraries.locate(
        explicit: explicit, executable: executable ?? file('server/ngx'), environment: environment);
    return found == null ? null : absolutePath(found);
  }

  String path(List<String> dirs) => [for (final d in dirs) joinPath(root, d)].join(Platform.isWindows ? ';' : ':');

  test('the one given, the one running, DART_SDK, then PATH', () {
    final given = sdk('given');
    final running = joinPath(sdk('running'), 'bin/$dart');
    final environment = {'DART_SDK': sdk('variable'), 'PATH': path(['none', 'onpath/bin'])};
    final onPath = sdk('onpath');
    expect(locate(explicit: given, executable: running, environment: environment), absolutePath(given));
    expect(locate(executable: running, environment: environment), joinPath(root, 'running'));
    expect(locate(environment: environment), joinPath(root, 'variable'));
    expect(locate(environment: {...environment, 'DART_SDK': joinPath(root, 'none')}), absolutePath(onPath));
    expect(locate(environment: {'PATH': path(['none'])}), isNull);
  });

  test('a directory that is no SDK is not used', () {
    file('given/bin/$dart');
    expect(locate(explicit: joinPath(root, 'given')), isNull);
    expect(locate(explicit: joinPath(root, 'given'), environment: {'DART_SDK': sdk('variable')}),
        joinPath(root, 'variable'));
  });

  test('the SDK of Flutter', () {
    file('flutter/bin/${Platform.isWindows ? 'dart.bat' : 'dart'}');
    sdk('flutter/bin/cache/dart-sdk');
    expect(locate(environment: {'PATH': path(['flutter/bin'])}), joinPath(root, 'flutter/bin/cache/dart-sdk'));
  });

  test('a link to the executable', () {
    final target = joinPath(sdk('Cellar/dart/libexec'), 'bin/$dart');
    Link(joinPath(root, 'bin/dart')).createSync(target, recursive: true);
    expect(locate(environment: {'PATH': path(['bin'])}), joinPath(root, 'Cellar/dart/libexec'));
  }, testOn: '!windows');

  test('the options of the server', () {
    expect(LanguageServerOptions.parse([]).dartSdk, isNull);
    final options = LanguageServerOptions.parse(['--dartSdk', '/a']);
    expect(options.dartSdk, '/a');
    expect(options.withInitializationOptions({'diagnosticsDelay': 1}).dartSdk, '/a');
    expect(options.withInitializationOptions({'dartSdk': '/b'}).dartSdk, '/b');
  });
}
