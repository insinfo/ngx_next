// `ngx migrate --from=ngdart` (lib/src/cli/migrate.dart): the rewrite of
// AngularDart import / export URIs, of pubspec.yaml, the removal of
// build.yaml, nested packages, dry runs and idempotency.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/migrate.dart';
import 'package:test/test.dart';

const _entry = "  ngx_next:\n    path: '../ngx_next'";

void main() {
  group('rewriteAngularDartUri', () {
    test('maps the libraries of every AngularDart package to package:ngx_next/compat', () {
      expect(rewriteAngularDartUri('package:ngdart/angular.dart')?.uri, 'package:ngx_next/compat/ngdart/angular.dart');
      expect(rewriteAngularDartUri('package:ngx_dart/angular.dart')?.uri,
          'package:ngx_next/compat/ngx_dart/angular.dart');
      expect(rewriteAngularDartUri('package:ngforms/ngforms.dart')?.uri, 'package:ngx_next/compat/ngforms/ngforms.dart');
      expect(rewriteAngularDartUri('package:ngrouter/testing.dart')?.uri,
          'package:ngx_next/compat/ngrouter/testing.dart');
      expect(rewriteAngularDartUri('package:ngtest/angular_test.dart')?.uri,
          'package:ngx_next/compat/ngtest/angular_test.dart');
      expect(rewriteAngularDartUri('package:ngx_test/ngx_test.dart')?.uri,
          'package:ngx_next/compat/ngx_test/ngx_test.dart');
    });

    test('ignores other URIs', () {
      expect(rewriteAngularDartUri('package:test/test.dart'), isNull);
      expect(rewriteAngularDartUri('dart:html'), isNull);
      expect(rewriteAngularDartUri('src/ngdart.dart'), isNull);
      expect(rewriteAngularDartUri('package:ngx_next/compat/ngdart/angular.dart'), isNull);
    });

    test('reports the libraries the compatibility layer does not provide', () {
      final r = rewriteAngularDartUri('package:ngdart/src/core/linker/app_view.dart')!;
      expect(r.uri, isNull);
      expect(r.problem, contains('is not provided by the compatibility layer'));
    });

    test('its table matches lib/compat', () {
      for (final MapEntry(key: package, value: libraries) in compatLibraries.entries) {
        expect(compatPackages[package], isNotNull, reason: package);
        final dir = Directory('lib/compat/${compatPackages[package]}');
        final actual = {
          for (final f in dir.listSync(recursive: true))
            if (f is File && f.path.endsWith('.dart')) f.path.substring(dir.path.length + 1).replaceAll(r'\', '/'),
        };
        expect(actual, libraries, reason: package);
      }
      expect(compatPackages.keys.toSet(), compatLibraries.keys.toSet());
    });
  });

  group('rewriteDartSource', () {
    test('rewrites import and export URIs, configurations included, and nothing else', () {
      const source = '''
// package:ngdart/angular.dart in a comment
import 'package:ngdart/angular.dart';
import "package:ngforms/ngforms.dart" as forms show NgForm;
import 'package:ngrouter/ngrouter.dart'
    if (dart.library.io) 'package:ngrouter/testing.dart';
export 'package:ngtest/ngtest.dart' hide NgTestBed;
import 'package:test/test.dart';

const uri = 'package:ngdart/angular.dart';
''';
      final issues = <MigrationIssue>[];
      final (out, changes) = rewriteDartSource(source, 'lib/a.dart', issues);
      expect(out, '''
// package:ngdart/angular.dart in a comment
import 'package:ngx_next/compat/ngdart/angular.dart';
import "package:ngx_next/compat/ngforms/ngforms.dart" as forms show NgForm;
import 'package:ngx_next/compat/ngrouter/ngrouter.dart'
    if (dart.library.io) 'package:ngx_next/compat/ngrouter/testing.dart';
export 'package:ngx_next/compat/ngtest/ngtest.dart' hide NgTestBed;
import 'package:test/test.dart';

const uri = 'package:ngdart/angular.dart';
''');
      expect(changes, hasLength(5));
      expect(issues, isEmpty);
      // Idempotent.
      final (again, moreChanges) = rewriteDartSource(out, 'lib/a.dart', issues);
      expect(again, out);
      expect(moreChanges, isEmpty);
    });

    test('reports the URIs it cannot rewrite, with their line', () {
      const source = "import 'package:ngdart/angular.dart';\nimport 'package:ngdart/src/meta.dart';\n";
      final issues = <MigrationIssue>[];
      final (out, _) = rewriteDartSource(source, 'lib/a.dart', issues);
      expect(out, contains("import 'package:ngdart/src/meta.dart';"));
      expect(issues.single.toString(), startsWith('lib/a.dart:2: package:ngdart/src/meta.dart is not provided'));
    });
  });

  group('rewritePubspec', () {
    test('replaces the AngularDart and build_runner dependencies with ngx_next', () {
      const pubspec = '''
name: app
environment:
  sdk: ^3.6.0

dependencies:
  ngdart: 8.0.0-dev.4
  # The router.
  ngrouter:
    git:
      url: https://example.com/ngrouter.git
      # A branch.
      ref: main
  http: any

dev_dependencies:
  build_runner: ^2.1.2
  build_web_compilers: ^4.0.0
  ngtest: 5.0.0-dev.3
  test: ^1.24.0
''';
      final r = rewritePubspec(pubspec, ngxNextEntry: _entry, addTest: true);
      expect(r.content, '''
name: app
environment:
  sdk: ^3.6.0

dependencies:
  # The router.
  http: any
  ngx_next:
    path: '../ngx_next'

dev_dependencies:
  test: ^1.24.0
''');
      expect(r.changes, [
        'remove dependencies: ngdart',
        'remove dependencies: ngrouter',
        'remove dev_dependencies: build_runner',
        'remove dev_dependencies: build_web_compilers',
        'remove dev_dependencies: ngtest',
        'add dependencies: ngx_next',
      ]);
      final again = rewritePubspec(r.content, ngxNextEntry: _entry, addTest: true);
      expect(again.changes, isEmpty);
      expect(again.content, r.content);
    });

    test('adds dependencies: and package:test when missing, keeping CRLF line ends', () {
      const pubspec = 'name: app\r\ndev_dependencies:\r\n  ngx_test: ^9.0.0-dev.2\r\n';
      final r = rewritePubspec(pubspec, ngxNextEntry: _entry, addTest: true);
      expect(r.content, 'name: app\r\ndependencies:\r\n  ngx_next:\r\n    path: \'../ngx_next\'\r\n\r\n'
          'dev_dependencies:\r\n  test: ^1.25.0\r\n');
      expect(r.changes, ['remove dev_dependencies: ngx_test', 'add dependencies: ngx_next', 'add dev_dependencies: test']);
    });

    test('removes the overrides of AngularDart packages', () {
      const pubspec = 'name: app\ndependencies:\n  ngx_next: any\ndependency_overrides:\n  ngdart:\n    path: ../ngdart\n';
      final r = rewritePubspec(pubspec, ngxNextEntry: _entry);
      expect(r.content, 'name: app\ndependencies:\n  ngx_next: any\ndependency_overrides:\n');
      expect(r.changes, ['remove dependency_overrides: ngdart']);
    });
  });

  group('planMigration', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('ngx_migrate_test');
      void write(String path, String content) {
        File('${root.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
      }

      write('pubspec.yaml', '''
name: app
dependencies:
  ngdart: 8.0.0-dev.4
dev_dependencies:
  build_runner: ^2.1.2
  ngtest: 5.0.0-dev.3
''');
      write('build.yaml', '''
targets:
  \$default:
    builders:
      build_web_compilers:entrypoint:
        options:
          dart2js_args: [-O4]
''');
      write('lib/app.dart', "import 'package:ngdart/angular.dart';\n");
      write('lib/app.template.dart', "import 'package:ngdart/angular.dart';\n");
      write('test/app_test.dart', "import 'package:ngtest/ngtest.dart';\nimport 'package:ngdart/src/x.dart';\n");
      write('.dart_tool/x.dart', "import 'package:ngdart/angular.dart';\n");
      // A nested package using AngularDart, and one that does not.
      write('example/pubspec.yaml', 'name: example\ndependencies:\n  ngdart: any\n  app:\n    path: ..\n');
      write('example/web/main.dart', "import 'package:ngdart/angular.dart';\n");
      write('tool/pubspec.yaml', 'name: tool\ndependencies:\n  args: any\n');
      write('tool/bin/tool.dart', "import 'package:ngdart/angular.dart';\n");
    });

    tearDown(() => root.deleteSync(recursive: true));

    String read(String path) => File('${root.path}/$path').readAsStringSync();

    test('plans, applies, and then has nothing to do', () {
      final plan = planMigration(root, ngxNextEntry: _entry);
      expect([for (final f in plan.files) f.path], [
        'lib/app.dart',
        'test/app_test.dart',
        'pubspec.yaml',
        'build.yaml',
        'example/web/main.dart',
        'example/pubspec.yaml',
      ]);
      expect(plan.files.firstWhere((f) => f.path == 'build.yaml').content, isNull);
      expect([for (final i in plan.issues) i.toString()], [
        startsWith('test/app_test.dart:2: package:ngdart/src/x.dart is not provided'),
        startsWith('build.yaml: build_web_compilers options are not carried over'),
      ]);
      expect(plan.notes, isNotEmpty);
      final summary = plan.summary(dryRun: true);
      expect(summary, contains('would change 6 files'));
      expect(summary, contains('Not migrated (2)'));

      // A dry run writes nothing.
      expect(read('lib/app.dart'), "import 'package:ngdart/angular.dart';\n");
      expect(File('${root.path}/build.yaml').existsSync(), isTrue);

      applyMigration(root, plan);
      expect(read('lib/app.dart'), "import 'package:ngx_next/compat/ngdart/angular.dart';\n");
      expect(read('example/web/main.dart'), "import 'package:ngx_next/compat/ngdart/angular.dart';\n");
      // Generated files, hidden directories and packages that do not use
      // AngularDart are not touched.
      expect(read('lib/app.template.dart'), "import 'package:ngdart/angular.dart';\n");
      expect(read('.dart_tool/x.dart'), "import 'package:ngdart/angular.dart';\n");
      expect(read('tool/bin/tool.dart'), "import 'package:ngdart/angular.dart';\n");
      expect(read('pubspec.yaml'), '''
name: app
dependencies:
  ngx_next:
    path: '../ngx_next'
dev_dependencies:
  test: ^1.25.0
''');
      expect(read('example/pubspec.yaml'),
          "name: example\ndependencies:\n  app:\n    path: ..\n  ngx_next:\n    path: '../ngx_next'\n");
      expect(File('${root.path}/build.yaml').existsSync(), isFalse);

      final again = planMigration(root, ngxNextEntry: _entry);
      expect(again.files, isEmpty);
      expect(again.notes, isEmpty);
      expect(again.summary(dryRun: false), startsWith('ngx migrate: nothing to change.'));
      // The URI that cannot be migrated is still reported.
      expect(again.issues, hasLength(1));
    });

    test('accepts a root with . and .. segments', () {
      final dir = Directory('${root.path}/lib/../.');
      final plan = planMigration(dir, ngxNextEntry: _entry);
      expect(plan.files.first.path, 'lib/app.dart');
      applyMigration(dir, plan);
      expect(read('lib/app.dart'), "import 'package:ngx_next/compat/ngdart/angular.dart';\n");
    });
  });
}
