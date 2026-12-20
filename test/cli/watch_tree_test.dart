@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/paths.dart';
import 'package:ngx_next/src/cli/serve/watcher.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:ngx_next/src/cli/watch_tree.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory(Directory.systemTemp.createTempSync('ngx_watch_test').resolveSymbolicLinksSync());
  });
  tearDown(() => root.deleteSync(recursive: true));

  String at(String path) => joinPath(root.path, path);
  File write(String path, [String text = 'x']) => File(at(path))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// Lets the platform start the watch, and deliver the events of what was
  /// written before it (macOS reports them).
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 400));

  // Linux needs the watch of each directory; the others have the two kinds.
  for (final perDirectory in [true, if (!Platform.isLinux) false]) {
    group(perDirectory ? 'one watch per directory' : 'recursive watch', () {
      late Set<String> seen;
      late StreamSubscription<FileSystemEvent> subscription;
      late StreamController<void> arrived;

      Future<void> watch({bool Function(String path)? skip}) async {
        seen = {};
        arrived = StreamController<void>.broadcast();
        subscription = watchTree(root.path, skip: skip, perDirectory: perDirectory).listen((e) {
          seen.addAll(pathsOf(e).map(normalizePath));
          arrived.add(null);
        });
        await settle();
        seen.clear();
      }

      tearDown(() async {
        await subscription.cancel();
        await arrived.close();
      });

      Future<void> expectSeen(String path) async {
        final wanted = at(path);
        final deadline = DateTime.now().add(const Duration(seconds: 15));
        while (!seen.contains(wanted)) {
          final left = deadline.difference(DateTime.now());
          if (left.isNegative) fail('$path was not reported; seen: $seen');
          await arrived.stream.first.timeout(left, onTimeout: () {});
        }
      }

      test('reports the files of nested directories', () async {
        write('a.dart');
        write('src/deep/b.dart');
        await watch();
        write('src/deep/b.dart', 'changed');
        await expectSeen('src/deep/b.dart');
        write('a.dart', 'changed');
        await expectSeen('a.dart');
        File(at('src/deep/b.dart')).deleteSync();
        await settle();
      });

      test('reports the files of new directories', () async {
        await watch();
        write('new/deep/c.dart');
        await expectSeen('new/deep/c.dart');
        seen.clear();
        write('new/deep/c.dart', 'changed');
        await expectSeen('new/deep/c.dart');
      });

      test('follows a directory that moves', () async {
        write('old/deep/d.dart');
        await watch();
        Directory(at('old')).renameSync(at('moved'));
        await expectSeen('moved/deep/d.dart');
        await settle();
        seen.clear();
        write('moved/deep/d.dart', 'changed');
        await expectSeen('moved/deep/d.dart');
        expect(seen, isNot(contains(at('old/deep/d.dart'))));
      });

      test('follows a directory that is deleted and created again', () async {
        write('src/e.dart');
        await watch();
        Directory(at('src')).deleteSync(recursive: true);
        await expectSeen('src');
        await settle();
        seen.clear();
        write('src/e.dart');
        await expectSeen('src/e.dart');
        seen.clear();
        write('src/e.dart', 'changed');
        await expectSeen('src/e.dart');
      });

      test('reports the target of a rename', () async {
        write('src/f.dart');
        await watch();
        // How editors save a file.
        write('src/f.tmp', 'changed').renameSync(at('src/f.dart'));
        await expectSeen('src/f.dart');
      });

      test('stops when cancelled', () async {
        write('src/g.dart');
        await watch();
        await subscription.cancel();
        write('src/g.dart', 'changed');
        await settle();
        expect(seen, isEmpty);
      });

      if (perDirectory) {
        test('does not watch the skipped directories', () async {
          write('.git/objects/h');
          write('src/h.dart');
          await watch(skip: (path) => path.endsWith('.git'));
          write('.git/objects/h', 'changed');
          write('src/h.dart', 'changed');
          await expectSeen('src/h.dart');
          expect(seen, isNot(contains(at('.git/objects/h'))));
        });
      }
    });
  }

  test('SourceWatcher reports the generated files of the dependencies only', () async {
    write('app/lib/src/a.dart');
    write('dep/lib/src/b.ngx.dart');
    final watcher = SourceWatcher([at('app/lib')], dependencyDirs: [at('dep/lib')]);
    addTearDown(watcher.close);
    final seen = <String>{};
    final done = Completer<void>();
    watcher.changes.listen((paths) {
      seen.addAll(paths);
      if (seen.contains(at('app/lib/src/a.dart')) && seen.contains(at('dep/lib/src/b.ngx.dart')) && !done.isCompleted) {
        done.complete();
      }
    });
    watcher.start();
    await settle();
    seen.clear();
    write('app/lib/src/a.ngx.dart');
    write('app/lib/src/a.dart', 'changed');
    write('dep/lib/src/b.ngx.dart', 'changed');
    await done.future.timeout(const Duration(seconds: 15));
    expect(seen, isNot(contains(at('app/lib/src/a.ngx.dart'))));
  });

  test('Builder.watch rebuilds for the files of nested directories', () async {
    write('pubspec.yaml', 'name: app\n');
    write('.dart_tool/package_config.json',
        '{"configVersion":2,"packages":[{"name":"app","rootUri":"../","packageUri":"lib/"}]}');
    write('lib/src/deep/a.dart', 'const a = 1;\n');
    final builder = Builder(BuildOptions(root: root, printDiagnostics: false))..build();
    final builds = StreamController<BuildStats>();
    final subscription = builder.watch(builds.add);
    await settle();
    write('lib/src/deep/a.dart', 'const a = 2;\n');
    await builds.stream.first.timeout(const Duration(seconds: 15));
    await subscription.cancel();
    await builds.close();
  });

  group('PackageConfig.localPackages', () {
    PackageConfig load(String packages, [String more = '']) =>
        PackageConfig.load(write('p/.dart_tool/package_config.json', '{"packages":[$packages]$more}'));
    String package(String name, String uri) => '{"name":"$name","rootUri":"$uri","packageUri":"lib/"}';
    final cache = Uri.directory(Directory.systemTemp.path).resolve('pub%20cache/');

    test('are those outside the cache of pub and of the SDK of Flutter', () {
      final config = load(
          [
            package('app', '../'),
            package('sibling', '../../sibling'),
            package('elsewhere', '${cache.resolve('../elsewhere')}'),
            package('hosted', '${cache.resolve('hosted/pub.dev/hosted-1.0.0')}'),
            package('flutter', '${cache.resolve('../flutter/packages/flutter')}'),
          ].join(','),
          ',"pubCache":"$cache","flutterRoot":"${cache.resolve('../flutter')}"');
      expect(config.localPackages, {'app', 'sibling', 'elsewhere'});
    });

    test('are those with a relative location when the cache is not known', () {
      final config = load('${package('app', '../')},${package('hosted', '${cache.resolve('hosted/hosted-1.0.0')}')}');
      expect(config.localPackages, {'app'});
    });
  });
}
