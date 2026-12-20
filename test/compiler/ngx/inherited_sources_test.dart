// The input transforms and query locators a directive inherits from a class
// of another library are source text of that library, and so are the tokens of
// the content queries for the component using it and the types of the
// constructor parameters a `super.x` parameter forwards to: the generated library names
// what they name there, whatever its source library imports.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  late Directory dir;
  late BuildStats stats;

  setUpAll(() {
    dir = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'lib/util.dart': r'''
import 'package:ngx_next/core.dart';

int twice(Object? v) => int.parse('$v') * 2;
int thrice(Object? v) => int.parse('$v') * 3;

@Injectable(providedIn: 'root')
class Service {
  final name = 'service';
}

abstract final class Transforms {
  static String upper(Object? v) => '$v'.toUpperCase();
}
''',
      'lib/token.dart': '''
import 'package:ngx_next/core.dart';

const label = InjectionToken<String>('label');

@Directive(selector: '[labelled]', providers: [ValueProvider(label, 'provided')])
class Labelled {}
''',
      'lib/base.dart': r'''
import 'package:ngx_next/core.dart';
import 'token.dart';
import 'util.dart';
import 'util.dart' as util;

Object? own(Object? v) => '<$v>';

mixin Queries {
  @ViewChild(Labelled)
  Object? labelled;

  @ViewChild('el', read: label)
  Object? text;
}

@Directive(selector: '[base]')
class Base {
  Base(this.service, [util.Service? other]) : same = identical(service, other);

  final Service service;
  final bool same;

  @Input('a', false, twice)
  Object? a;

  @Input('b', false, util.Transforms.upper)
  Object? b;

  @Input('c', false, own)
  Object? c;

  final signal = viewChild<Object?>(Labelled, read: label);
}

@Directive(selector: '[host]')
class HostDir {
  @ContentChild(label)
  Object? content;
}
''',
      // Another `twice`, and the prefix `util` for something else.
      'lib/sub.dart': '''
import 'package:ngx_next/core.dart' hide label;
import 'base.dart' hide own;
import 'token.dart' show Labelled;
import 'other.dart';
import 'other.dart' as util;

@Component(
  selector: 'sub-cmp',
  template: '<i labelled #el></i>{{ a }} {{ b }} {{ c }} {{ d }}',
  imports: [Labelled],
  changeDetection: ChangeDetectionStrategy.eager,
)
class Sub extends Base with Queries {
  Sub(super.service, super.other);

  @Input('d', false, twice)
  Object? d;
}

@Component(selector: 'app-root', template: '<sub-cmp a="2" b="x" c="y" d="z"/><p host><i labelled></i></p>', imports: [Sub, HostDir, Labelled])
class App {
  @ViewChild(Sub)
  Sub? sub;

  @ViewChild(HostDir)
  HostDir? host;
}
''',
      'lib/other.dart': r'''
Object? twice(Object? v) => '$v$v';
Object? own(Object? v) => 'other';
''',
      'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/sub.ngx.dart';

void main() {
  final fixture = TestBed.createComponent(AppNgDef)..detectChanges();
  final sub = fixture.componentInstance.sub!;
  print([sub.a, sub.b, sub.c, sub.d].join(' '));
  print([sub.service.name, sub.same].join(' '));
  print([sub.labelled.runtimeType, sub.text, sub.signal(), fixture.componentInstance.host!.content].join(' '));
}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  test('builds', () => expect(stats.diagnostics, isEmpty));

  test('the sources name what they name in their library', () async {
    // Not `dart run`, which may resolve the packages of the fixture again.
    final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect((result.stdout as String).trim().split(RegExp('\r?\n')), [
      '4 X <y> zz',
      'service true',
      'Labelled provided provided provided',
    ]);
  });

  test('a name with the same meaning in both libraries is left as written', () {
    final generated = File('${dir.path}/lib/base.ngx.dart').readAsStringSync();
    expect(generated, contains(r'const BaseNgTransform$a = twice;'));
    final sub = File('${dir.path}/lib/sub.ngx.dart').readAsStringSync();
    expect(sub, contains(r'const SubNgTransform$d = twice;'));
  });
}
