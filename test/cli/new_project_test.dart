import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/application/application_builder.dart';
import 'package:ngx_next/src/cli/application/options.dart';
import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/new_project.dart';
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart' show DartSdk;
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';

void main() {
  late Directory parent;
  setUp(() => parent = Directory.systemTemp.createTempSync('ngx_new_test'));
  tearDown(() => parent.deleteSync(recursive: true));

  test('scaffolds an app with a path dependency', () {
    final dir = createProject(NewProjectOptions(name: 'my_app', path: '/src/ngx_next/', parent: parent.path));
    String read(String p) => File('${dir.path}/$p').readAsStringSync();
    expect(read('pubspec.yaml'), contains("name: my_app"));
    // On Windows `/src/ngx_next` is rooted on the current drive.
    final expected = Platform.isWindows ? '${Directory.current.path.substring(0, 2).toUpperCase()}/src/ngx_next' : '/src/ngx_next';
    expect(read('pubspec.yaml'), contains("  ngx_next:\n    path: '$expected'"));
    expect(read('pubspec.yaml'), contains("sdk: '>=3.6.0 <4.0.0'"));
    expect(read('web/index.html'), contains('<script defer src="main.dart.js"></script>'));
    expect(read('web/index.html'), contains('<app-root></app-root>'));
    expect(read('web/main.dart'), contains("import 'package:my_app/app.ngx.dart';"));
    expect(read('web/main.dart'), contains('bootstrapApplication(AppNgDef)'));
    expect(read('lib/app.dart'), contains("selector: 'app-root'"));
    expect(read('lib/app.dart'), contains("final title = 'Welcome to my_app!';"));
    // As `ng new`: the application only, without --ssr.
    expect(File('${dir.path}/bin/server.dart').existsSync(), isFalse);
    expect(File('${dir.path}/lib/main.server.dart').existsSync(), isFalse);
    expect(read('.gitignore'), contains('*.ngx.dart'));
    // The application output, as with `ng new`.
    expect(read('.gitignore'), contains('\n/dist\n'));
    expect(jsonDecode(read('ngx.json')), {'browser': 'web/main.dart'});
    expect(read('README.md'), contains('dist/my_app/browser'));
  });

  test('--ssr: the server application, the server and the server output (as `ng new --ssr`)', () async {
    final dir = createProject(NewProjectOptions(name: 'fixture', path: '/x', parent: parent.path, ssr: true));
    String read(String p) => File('${dir.path}/$p').readAsStringSync();
    expect(jsonDecode(read('ngx.json')), {
      'browser': 'web/main.dart',
      'server': 'lib/main.server.dart',
      'outputMode': 'server',
      'ssr': {'entry': 'bin/server.dart'},
      'security': {'allowedHosts': []},
    });
    expect(read('web/main.dart'), contains('provideClientHydration([withEventReplay()])'));
    expect(read('lib/main.server.dart'), contains('provideServerRendering(features: [withRoutes(serverRoutes)])'));
    expect(read('lib/app.routes.server.dart'), contains("ServerRoute(path: '**', renderMode: RenderMode.prerender)"));
    expect(read('bin/server.dart'), contains('AngularIoAppEngine()'));
    expect(read('bin/server.dart'), contains("Platform.environment['PORT']"));
    expect(read('README.md'), contains('dist/fixture/server/server'));
    // dart format parses the files and fails on syntax errors.
    final format = await Process.run(Platform.resolvedExecutable,
        ['format', '--output=none', '--set-exit-if-changed', 'lib', 'web', 'bin'], workingDirectory: dir.path);
    expect(format.stderr, isNot(contains('Could not format')));

    // `ngx build` (against this ngx_next) and its server.
    final files = {
      for (final f in dir.listSync(recursive: true).whereType<File>())
        f.path.substring(dir.path.length + 1): f.readAsStringSync(),
    };
    final pkg = setUpPackage(files);
    addTearDown(() => deleteUsedDirectory(pkg));
    final configurations = ['production'];
    final stats = Builder(BuildOptions(
            root: pkg, styles: loadStyleOptions(pkg.path, configurations: configurations), printDiagnostics: false))
        .build();
    expect(stats.diagnostics, isEmpty);
    final options =
        normalizeApplicationOptions(pkg.path, loadProjectOptions(pkg.path, configurations: configurations));
    final log = <String>[];
    final result = await buildApplication(options, sdk: DartSdk.detect(), onLog: log.add);
    expect(result.errors, isEmpty, reason: log.join('\n'));
    expect(log.join('\n'), contains('Prerendered 1 static route.'));
    final browser = '${pkg.path}/dist/fixture/browser';
    expect(File('$browser/index.csr.html').existsSync(), isTrue);
    expect(File('$browser/index.html').readAsStringSync(), contains('Welcome to fixture!'));
    final exe = '${pkg.path}/dist/fixture/server/${Platform.isWindows ? 'server.exe' : 'server'}';
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    final server = await Process.start(exe, [], environment: {'HOST': '127.0.0.1', 'PORT': '$port', 'NG_ALLOWED_HOSTS': '127.0.0.1'});
    addTearDown(server.kill);
    final serverOutput = StringBuffer();
    server.stdout.transform(utf8.decoder).listen(serverOutput.write);
    server.stderr.transform(utf8.decoder).listen(serverOutput.write);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<(int, String)> get(String path) async {
      final end = DateTime.now().add(const Duration(seconds: 30));
      while (true) {
        try {
          final response = await (await client.get('127.0.0.1', port, path)).close();
          return (response.statusCode, await response.transform(utf8.decoder).join());
        } on SocketException {
          if (DateTime.now().isAfter(end)) fail('The server did not start: $serverOutput');
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    }

    final (status, html) = await get('/');
    expect(status, 200, reason: '$serverOutput');
    expect(html, contains('Welcome to fixture!'));
    expect(html, contains('ng-server-context="ssg"'));
    final script = RegExp(r'src="(main-[A-Z2-7]{8}\.js)"').firstMatch(html)![1]!;
    expect((await get('/$script')).$1, 200);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('relative paths are absolute and written with forward slashes', () {
    final pkg = Directory('${parent.path}/pkgs/ngx_next')..createSync(recursive: true);
    final dir = createProject(NewProjectOptions(
        name: 'rel', path: '${parent.path}${Platform.pathSeparator}pkgs${Platform.pathSeparator}.${Platform.pathSeparator}ngx_next', parent: parent.path));
    final pubspec = File('${dir.path}/pubspec.yaml').readAsStringSync();
    final path = RegExp(r"^    path: '(.*)'$", multiLine: true).firstMatch(pubspec)![1]!;
    expect(path, isNot(contains(r'\')));
    expect(path, isNot(contains('/./')));
    expect(path, endsWith('/pkgs/ngx_next'));
    expect(Directory(path).resolveSymbolicLinksSync(), pkg.resolveSymbolicLinksSync());
  });

  test('git dependency with ref', () {
    final dir = createProject(NewProjectOptions(name: 'g', git: 'https://example.com/ngx_next.git', ref: 'main', parent: parent.path));
    expect(File('${dir.path}/pubspec.yaml').readAsStringSync(),
        contains('  ngx_next:\n    git:\n      url: https://example.com/ngx_next.git\n      ref: main\n'));
  });

  test('generated Dart files have no syntax errors', () async {
    final dir = createProject(NewProjectOptions(name: 'syn', path: '/x', parent: parent.path));
    // dart format parses the files and fails on syntax errors.
    final r = await Process.run(Platform.resolvedExecutable,
        ['format', '--output=none', '--set-exit-if-changed', 'lib', 'web', 'bin'], workingDirectory: dir.path);
    expect(r.stderr, isNot(contains('Could not format')));
    expect(r.stderr, isNot(contains('error')));
  });

  test('rejects invalid names and non-empty directories', () {
    expect(() => createProject(NewProjectOptions(name: 'My-App', path: '/x', parent: parent.path)), throwsArgumentError);
    expect(() => createProject(NewProjectOptions(name: 'class', path: '/x', parent: parent.path)), throwsArgumentError);
    createProject(NewProjectOptions(name: 'dup', path: '/x', parent: parent.path));
    expect(() => createProject(NewProjectOptions(name: 'dup', path: '/x', parent: parent.path)), throwsArgumentError);
    createProject(NewProjectOptions(name: 'dup', path: '/x', parent: parent.path, force: true));
  });

  for (final style in ['scss', 'sass', 'less']) {
    test('--style=$style: component and global styles, inlineStyleLanguage, builds cleanly', () {
      final dir = createProject(NewProjectOptions(name: 'fixture', path: '/x', parent: parent.path, style: style));
      String read(String p) => File('${dir.path}/$p').readAsStringSync();
      expect(read('lib/app.dart'), contains("styleUrl: 'app.$style',"));
      expect(File('${dir.path}/web/styles.css').existsSync(), isFalse);
      expect(read('web/index.html'), contains('href="styles.css"'));
      expect(read('.gitignore'), contains('web/styles.css'));
      expect(loadStyleOptions(dir.path).inlineStyleLanguage.name, style);
      expect(jsonDecode(read('ngx.json')), {'browser': 'web/main.dart', 'inlineStyleLanguage': style});
      // Build the generated app (against this ngx_next).
      final files = {
        for (final f in dir.listSync(recursive: true).whereType<File>())
          f.path.substring(dir.path.length + 1): f.readAsStringSync(),
      };
      final pkg = setUpPackage(files);
      addTearDown(() => pkg.deleteSync(recursive: true));
      final stats = Builder(BuildOptions(root: pkg, styles: loadStyleOptions(pkg.path), printDiagnostics: false)).build();
      expect([...stats.diagnostics, ...stats.styleDiagnostics], isEmpty);
      expect(File('${pkg.path}/lib/app.ngx.dart').readAsStringSync(), contains('color: #c3002f;'));
      expect(File('${pkg.path}/web/styles.css').readAsStringSync(), contains('font-family: system-ui, sans-serif;'));
    });
  }

  test('--style=css keeps CSS', () {
    final dir = createProject(NewProjectOptions(name: 'plain', path: '/x', parent: parent.path));
    expect(File('${dir.path}/web/styles.css').existsSync(), isTrue);
    expect(jsonDecode(File('${dir.path}/ngx.json').readAsStringSync()), {'browser': 'web/main.dart'});
    expect(File('${dir.path}/lib/app.dart').readAsStringSync(), contains("styles: ['h1 { color: #c3002f; }'],"));
  });

  test('the application output of the new app: dist/<name>/browser with index.html', () async {
    final dir = createProject(NewProjectOptions(name: 'fixture', path: '/x', parent: parent.path));
    final files = {
      for (final f in dir.listSync(recursive: true).whereType<File>())
        f.path.substring(dir.path.length + 1): f.readAsStringSync(),
    };
    final pkg = setUpPackage(files);
    addTearDown(() => pkg.deleteSync(recursive: true));
    final configurations = ['production'];
    final stats = Builder(BuildOptions(
            root: pkg, styles: loadStyleOptions(pkg.path, configurations: configurations), printDiagnostics: false))
        .build();
    expect(stats.diagnostics, isEmpty);
    final options =
        normalizeApplicationOptions(pkg.path, loadProjectOptions(pkg.path, configurations: configurations));
    final result = await buildApplication(options, sdk: DartSdk.detect(), onLog: (_) {});
    expect(result.errors, isEmpty);
    final browser = '${pkg.path}/dist/fixture/browser';
    final html = File('$browser/index.html').readAsStringSync();
    expect(html, matches(RegExp(r'<script defer src="main-[A-Z2-7]{8}\.js"')));
    expect(html, contains('<app-root></app-root>'));
    expect(result.files, contains('3rdpartylicenses.txt'));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
