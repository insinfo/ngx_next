import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/new_project.dart';
import 'package:ngx_next/src/cli/project_config.dart';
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
    expect(read('bin/server.dart'), contains("Platform.environment['PORT']"));
    expect(read('bin/server.dart'), contains('html = criticalCss.inline(html);'));
    expect(read('bin/server.dart'), contains("stderr.writeln('SSR failed for \${request.uri}: \$e\\n\$st');"));
    expect(read('.gitignore'), contains('*.ngx.dart'));
  });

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
    expect(File('${dir.path}/ngx.json').existsSync(), isFalse);
    expect(File('${dir.path}/lib/app.dart').readAsStringSync(), contains("styles: ['h1 { color: #c3002f; }'],"));
  });
}
