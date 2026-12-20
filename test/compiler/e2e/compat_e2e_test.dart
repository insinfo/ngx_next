// End-to-end: an AngularDart application (fixture_compat, written against
// package:ngx_next/compat/ngdart/angular.dart) built by the ngx builder:
// the `.template.dart` libraries AngularDart applications import, their
// build cache, and a dart2js compile of the application (runApp, a
// generated injector, ComponentLoader, an Angular-style component used by
// an AngularDart one). The dialect's run-time behaviour is tested in
// test/compat/core/dialect_test.dart.
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  group('fixture_compat', () {
    late Directory dir;
    late BuildStats stats;

    BuildStats build() => Builder(BuildOptions(root: dir, dirs: const ['lib', 'web'], printDiagnostics: false)).build();

    setUpAll(() {
      dir = setUpFixture('fixture_compat');
      stats = build();
    });

    tearDownAll(() {
      if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
    });

    File file(String path) => File('${dir.path}/$path');

    test('builds without diagnostics', () {
      expect(stats.errors, 0, reason: '${stats.diagnostics}');
      expect(stats.warnings, 0, reason: '${stats.diagnostics}');
    });

    test('emits .template.dart next to libraries with AngularDart components or injectors', () {
      expect(
          file('lib/app.template.dart').readAsStringSync(),
          allOf(contains("export 'app.ngx.dart' show"), contains('AppComponentNgFactory'),
              contains('PopupComponentNgFactory')));
      expect(file('web/main.template.dart').readAsStringSync(), contains(r'rootInjector$Injector'));
      // Angular-style components have no AngularDart factory.
      expect(file('lib/v22.template.dart').existsSync(), isFalse);
      expect(file('lib/v22.ngx.dart').existsSync(), isTrue);
    });

    test('.template.dart libraries are cached and restored', () {
      final again = build();
      expect(again.writtenFiles, 0);
      file('lib/app.template.dart').deleteSync();
      final restored = build();
      expect(restored.writtenFiles, greaterThan(0));
      expect(file('lib/app.template.dart').existsSync(), isTrue);
    });

    test('generated code names no machine-specific path', () {
      for (final path in ['lib/app.ngx.dart', 'lib/app.template.dart', 'web/main.ngx.dart']) {
        expect(file(path).readAsStringSync(), isNot(contains(dir.path)), reason: path);
      }
    });

    test('the application compiles with dart2js', () async {
      final run = await Process.run(
        Platform.resolvedExecutable,
        ['compile', 'js', '-O1', '-o', '${dir.path}/out/main.dart.js', 'web/main.dart'],
        workingDirectory: dir.path,
      );
      expect(run.exitCode, 0, reason: '${run.stdout}\n${run.stderr}');
      expect(file('out/main.dart.js').lengthSync(), greaterThan(0));
    });
  });

  group('diagnostics', () {
    late Directory dir;
    tearDown(() => dir.deleteSync(recursive: true));

    BuildStats build(String source) {
      dir = setUpPackage({'lib/a.dart': source});
      return Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    }

    test('a duplicate reference is a warning in AngularDart templates', () {
      final stats = build('''
import 'package:ngx_next/compat/ngdart/angular.dart';

@Component(selector: 'a-comp', template: '<input #box><input #box>')
class AComponent {}
''');
      expect(stats.errors, 0, reason: '${stats.diagnostics}');
      expect(stats.warnings, 1, reason: '${stats.diagnostics}');
    });

    test('a duplicate reference is an error in Angular templates on the same element only', () {
      BuildStats withTemplate(String template) => build('''
import 'package:ngx_next/core.dart';

@Component(selector: 'a-comp', template: '$template')
class AComponent {}
''');
      var stats = withTemplate('<input #box><input #box>');
      expect(stats.errors, 0, reason: '${stats.diagnostics}');
      stats = withTemplate('<input #box #box>');
      expect(stats.errors, 1, reason: '${stats.diagnostics}');
    });

    test('providers cannot name private classes', () {
      final stats = build('''
import 'package:ngx_next/compat/ngdart/angular.dart';

class _Service {}

@Component(selector: 'a-comp', template: '', providers: [ClassProvider(_Service)])
class AComponent {}
''');
      expect(stats.diagnostics.map((d) => d.code), contains('NGX0001'));
    });

    test('blocks, @let and ICU expressions are text in AngularDart templates', () {
      final stats = build('''
import 'package:ngx_next/compat/ngdart/angular.dart';

@Component(selector: 'a-comp', template: '<p>@let x = 1; {n, plural, =1 {one}}</p>')
class AComponent {}
''');
      expect(stats.errors, 0, reason: '${stats.diagnostics}');
    });
  });
}
