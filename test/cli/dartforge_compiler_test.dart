// `ngx serve --compiler dartforge`, with a fake compiler process
// (fake_dartforge.dart) and, when the DARTFORGE environment variable names
// the executable, with the real one.
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/paths.dart';
import 'package:ngx_next/src/cli/serve/dartforge_compiler.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root;
  final sdk = DartSdk.detect();

  setUp(() {
    tmp = Directory(Directory.systemTemp.createTempSync('ngx_dartforge').resolveSymbolicLinksSync());
    root = normalizePath(tmp.path);
    Directory('$root/web').createSync();
    Directory('$root/lib').createSync();
    Directory('$root/.dart_tool').createSync();
    File('$root/web/main.dart')
        .writeAsStringSync("import 'package:app/greet.dart';\nvoid main() => print(greet('dev'));\n");
    File('$root/lib/greet.dart').writeAsStringSync("String greet(String n) => 'Hello, \$n!';\n");
    File('$root/.dart_tool/package_config.json').writeAsStringSync(jsonEncode({
      'configVersion': 2,
      'packages': [
        {'name': 'app', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'},
      ],
    }));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// The path the compiler spells for [rel] (with `\` on Windows).
  String at(String rel) => joinPath(root, rel);

  void mode(String m) => File('$root/fake_mode').writeAsStringSync(m);
  List<Object?> log() => [for (final l in File('$root/fake_log').readAsLinesSync()) jsonDecode(l)];

  DartForgeCompiler compiler({String? executable, List<String>? leading}) {
    final c = DartForgeCompiler(
      executable: executable ?? Platform.resolvedExecutable,
      leadingArguments: leading ?? [File('test/cli/fake_dartforge.dart').absolute.path],
      root: root,
      entry: '$root/web/main.dart',
      webDir: '$root/web',
      outDir: '$root/.dart_tool/ngx/serve',
      sdk: sdk,
      packagesFile: at('.dart_tool/package_config.json'),
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<String> text(CompiledAsset? a) async {
    expect(a, isNotNull);
    return a!.bytes != null ? utf8.decode(a.bytes!) : a.file!.readAsString();
  }

  const greet = '/__ngx/dartforge/packages/app/greet.js';

  group('protocol', () {
    test('compiles, recompiles the changed files and serves the modules', () async {
      mode('ok');
      final c = compiler();
      final start = await c.start();
      expect(start.success, isTrue, reason: '${start.diagnostics}');
      expect(start.detail, '2 modules');
      expect(start.changedModules, isNull, reason: 'a whole build');
      expect(c.entryUrlPath, '/main.dart.js');
      expect(await text(await c.asset('/main.dart.js')), contains('import("/__ngx/dartforge/main.mjs")'));
      final entry = await c.asset('/__ngx/dartforge/main.mjs');
      expect(entry!.contentType, contains('javascript'));
      final first = await c.asset(greet);
      expect(await text(first), contains('request 1'));

      final r = await c.recompile({at('lib/greet.dart'), at('lib/gone.dart'), at('web/styles.css')});
      expect(r.success, isTrue);
      expect(r.detail, '1 module recompiled');
      expect(r.changedModules, [greet]);
      final second = await c.asset(greet);
      expect(await text(second), contains('request 2'));
      expect(second!.etag, isNot(first!.etag));

      expect(await c.asset('/__ngx/dartforge/../../../pubspec.yaml'), isNull);
      expect(await c.asset('/__ngx/dartforge/missing.js'), isNull);
      expect(await c.asset('/other.js'), isNull);

      await c.dispose();
      final [args, compile, recompile, end] = log();
      expect((args as List).take(2), ['dev', at('web/main.dart')]);
      expect(args, containsAllInOrder(['--protocol', '--packages', at('.dart_tool/package_config.json'), '--sdk']));
      expect(compile, {'t': 'compile', 'id': 1});
      expect(recompile, {
        't': 'compile', 'id': 2,
        'changed': [at('lib/greet.dart')],
        'removed': [at('lib/gone.dart')],
      });
      expect(end, {'t': 'end'});
    });

    test('a change without Dart files does not ask for a compilation', () async {
      mode('ok');
      final c = compiler();
      await c.start();
      expect((await c.recompile({'$root/web/styles.css'})).success, isTrue);
      expect(log(), hasLength(2));
    });

    test('reports the diagnostics and keeps the last good modules', () async {
      mode('ok');
      final c = compiler();
      await c.start();
      mode('error');
      final r = await c.recompile({at('lib/greet.dart')});
      expect(r.success, isFalse);
      final d = r.diagnostics.single;
      expect(d.isError, isTrue);
      expect(d.source, 'dartforge');
      expect(d.location, 'lib/greet.dart:1:27');
      expect(d.code, 'return_of_invalid_type');
      expect(d.message, 'Wrong type.');
      expect(d.context, 'String greet() => 1;\n   ^');
      expect(await text(await c.asset(greet)), contains('request 1'));
    });

    test('the script is empty until a build succeeds', () async {
      mode('error');
      final c = compiler();
      expect((await c.start()).success, isFalse);
      final empty = await c.asset('/main.dart.js');
      expect(await text(empty), isNot(contains('import(')));
      mode('ok');
      expect((await c.recompile({at('lib/greet.dart')})).success, isTrue);
      final boot = await c.asset('/main.dart.js');
      expect(await text(boot), contains('import('));
      expect(boot!.etag, isNot(empty!.etag));
    });

    test('a request it does not understand is an error', () async {
      mode('refuse');
      final r = await compiler().start();
      expect(r.success, isFalse);
      expect(r.diagnostics.single.message, contains('no such request'));
    });

    test('is restarted on the next change after it exits', () async {
      mode('ok');
      final c = compiler();
      await c.start();
      mode('crash');
      final crashed = await c.recompile({at('lib/greet.dart')});
      expect(crashed.success, isFalse);
      expect(crashed.diagnostics.single.message, contains('exited with code 101'));
      expect(crashed.diagnostics.single.context, contains('thread main panicked'));
      expect(await text(await c.asset(greet)), contains('request 1'));
      mode('ok');
      final r = await c.recompile({at('web/main.dart')});
      expect(r.success, isTrue, reason: '${r.diagnostics}');
      expect(log().last, {'t': 'compile', 'id': 1}, reason: 'a new process reads every file');
    });

    test('another protocol is refused', () async {
      mode('protocol');
      final r = await compiler().start();
      expect(r.success, isFalse);
      expect(r.diagnostics.single.message, contains('"dfdev/9"'));
    });

    test('an executable that cannot run is an error, not an exception', () async {
      final r = await compiler(executable: '$root/missing', leading: const []).start();
      expect(r.success, isFalse);
      expect(r.diagnostics.single.message, contains('Cannot run DartForge'));
    });
  });

  group('executable', () {
    final name = Platform.isWindows ? 'dartforge.exe' : 'dartforge';
    late String file;
    setUp(() {
      file = at(name);
      File(file).writeAsStringSync('');
    });

    test('is the one of the option, the variable or the PATH', () {
      final other = at('other');
      File(other).writeAsStringSync('');
      String find({String? override, String? variable, String? path}) => normalizePath(findDartForge(
          override: override, environment: {if (variable != null) 'DARTFORGE': variable, if (path != null) 'PATH': path}));
      expect(find(override: other, variable: file), other);
      expect(find(variable: other, path: root), other);
      expect(find(path: root), file);
    });

    test('that is missing is an error that says what to do', () {
      expect(() => findDartForge(environment: const {}),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('--dartforge <file>'))));
      expect(() => findDartForge(override: '$root/nope', environment: {'PATH': root}),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('nope'))));
    });
  });

  final real = Platform.environment[dartForgeVariable];
  test('the real compiler', () async {
    final c = compiler(executable: real, leading: const []);
    final start = await c.start();
    expect(start.success, isTrue, reason: '${start.diagnostics}');
    expect(await text(await c.asset(greet)), contains('Hello, '));

    File('$root/lib/greet.dart').writeAsStringSync('String greet(String n) => 1;\n');
    final refused = await c.recompile({at('lib/greet.dart')});
    expect(refused.success, isFalse);
    expect(refused.diagnostics.first.location, 'lib/greet.dart:1:27');
    expect(await text(await c.asset(greet)), contains('Hello, '));

    File('$root/lib/greet.dart').writeAsStringSync("String greet(String n) => 'Hi, \$n!';\n");
    expect((await c.recompile({at('lib/greet.dart')})).success, isTrue);
    expect(await text(await c.asset(greet)), contains('Hi, '));
  }, skip: real == null ? 'set $dartForgeVariable to the dartforge executable' : null);
}
