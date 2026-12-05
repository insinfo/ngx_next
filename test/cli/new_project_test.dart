import 'dart:io';

import 'package:ngx_next/src/cli/new_project.dart';
import 'package:test/test.dart';

void main() {
  late Directory parent;
  setUp(() => parent = Directory.systemTemp.createTempSync('ngx_new_test'));
  tearDown(() => parent.deleteSync(recursive: true));

  test('scaffolds an app with a path dependency', () {
    final dir = createProject(NewProjectOptions(name: 'my_app', path: '/src/ngx_next/', parent: parent.path));
    String read(String p) => File('${dir.path}/$p').readAsStringSync();
    expect(read('pubspec.yaml'), contains("name: my_app"));
    expect(read('pubspec.yaml'), contains("  ngx_next:\n    path: '/src/ngx_next'"));
    expect(read('pubspec.yaml'), contains("sdk: '>=3.6.2 <4.0.0'"));
    expect(read('web/index.html'), contains('<script defer src="main.dart.js"></script>'));
    expect(read('web/index.html'), contains('<app-root></app-root>'));
    expect(read('web/main.dart'), contains("import 'package:my_app/app.ngx.dart';"));
    expect(read('web/main.dart'), contains('bootstrapApplication(AppNgDef)'));
    expect(read('lib/app.dart'), contains("selector: 'app-root'"));
    expect(read('lib/app.dart'), contains("final title = 'Welcome to my_app!';"));
    expect(read('bin/server.dart'), contains("Platform.environment['PORT']"));
    expect(read('bin/server.dart'), contains("stderr.writeln('SSR failed for \${request.uri}: \$e\\n\$st');"));
    expect(read('.gitignore'), contains('*.ngx.dart'));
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
}
