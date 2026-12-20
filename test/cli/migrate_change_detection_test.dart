// `ngx migrate change-detection-eager`: the cases of Angular 22's
// packages/core/schematics/migrations/change-detection-eager/migration.spec.ts,
// and those of Dart (prefixes, show and hide, part files, the AngularDart
// dialect).
library;

import 'dart:io';

import 'package:ngx_next/src/cli/migrate.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('ngx_migrate_cd_');
    File('${root.path}/pubspec.yaml').writeAsStringSync('name: app\n');
  });
  tearDown(() => root.deleteSync(recursive: true));

  void write(String path, String text) => File('${root.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// The migrated text of each changed file.
  Map<String, String> migrate() {
    final plan = planChangeDetectionEager(root);
    applyMigration(root, plan);
    return {for (final f in plan.files) f.path: f.content!};
  }

  test('adds the strategy before the last argument, on a line of its own', () {
    write('lib/a.dart', '''
import 'package:ngx_next/core.dart';

@Component(
  selector: 'a-x',
  template: '',
)
class A {}
''');
    expect(migrate()['lib/a.dart'], '''
import 'package:ngx_next/core.dart';

@Component(
  selector: 'a-x',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '',
)
class A {}
''');
  });

  test('on the line of the arguments when they are on one line', () {
    write('lib/a.dart', '''
import 'package:ngx_next/core.dart';

@Component(selector: 'a-x', template: '')
class A {}
''');
    expect(migrate()['lib/a.dart'], contains("@Component(selector: 'a-x', changeDetection: ChangeDetectionStrategy.eager, template: '')"));
  });

  test('leaves an explicit strategy alone', () {
    write('lib/a.dart', '''
import 'package:ngx_next/core.dart';

@Component(selector: 'a-x', template: '', changeDetection: ChangeDetectionStrategy.onPush)
class A {}

@Component(selector: 'b-x', template: '', changeDetection: ChangeDetectionStrategy.eager)
class B {}
''');
    expect(migrate(), isEmpty);
  });

  test('uses the prefix of the import', () {
    write('lib/a.dart', '''
import 'package:ngx_next/core.dart' as ng;

@ng.Component(selector: 'a-x', template: '')
class A {}
''');
    expect(migrate()['lib/a.dart'], contains('changeDetection: ng.ChangeDetectionStrategy.eager, '));
  });

  test('adds ChangeDetectionStrategy to a show list, once', () {
    write('lib/a.dart', '''
import 'package:ngx_next/core.dart' show Component, Input hide Output;

@Component(selector: 'a-x', template: '')
class A {}

@Component(selector: 'b-x', template: '')
class B {}
''');
    final out = migrate()['lib/a.dart']!;
    expect(out, startsWith("import 'package:ngx_next/core.dart' show Component, Input, ChangeDetectionStrategy hide Output;"));
    expect('ChangeDetectionStrategy.eager'.allMatches(out), hasLength(2));
  });

  test('reports what it cannot make visible', () {
    write('lib/a.dart', '''
import 'package:ngx_next/core.dart' hide ChangeDetectionStrategy;

@Component(selector: 'a-x', template: '')
class A {}
''');
    final plan = planChangeDetectionEager(root);
    expect(plan.files, isEmpty);
    expect(plan.issues.single.toString(), startsWith('lib/a.dart:3: ChangeDetectionStrategy'));
  });

  test('migrates parts with the imports of their library', () {
    write('lib/lib.dart', '''
import 'package:ngx_next/core.dart' as ng show Component;

part 'src/b.dart';
''');
    write('lib/src/b.dart', '''
part of '../lib.dart';

@ng.Component(selector: 'b-x', template: '')
class B {}
''');
    final out = migrate();
    expect(out['lib/src/b.dart'], contains('changeDetection: ng.ChangeDetectionStrategy.eager, '));
    expect(out['lib/lib.dart'], contains('show Component, ChangeDetectionStrategy;'));
  });

  test('leaves the AngularDart dialect and other libraries alone', () {
    write('lib/a.dart', '''
import 'package:ngx_next/compat/ngdart/angular.dart';

@Component(selector: 'a-x', template: '')
class A {}
''');
    write('lib/b.dart', '''
import 'package:other/component.dart';

@Component(selector: 'b-x', template: '')
class B {}
''');
    expect(migrate(), isEmpty);
  });

  test('changes nothing the second time, nor in generated files', () {
    write('lib/a.dart', '''
import 'package:ngx_next/core.dart';

@Component(selector: 'a-x', template: '')
class A {}
''');
    write('lib/a.ngx.dart', '''
import 'package:ngx_next/core.dart';

@Component(selector: 'g-x', template: '')
class G {}
''');
    expect(migrate().keys, ['lib/a.dart']);
    expect(migrate(), isEmpty);
  });
}
