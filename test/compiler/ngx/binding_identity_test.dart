// A binding keeps the value it creates until what it is made of changes:
// literals with spreads (`ɵɵpureFunction`), arrow functions
// (`ɵɵarrowFunction`) and the methods of superclasses. It creates the literals
// and the functions for the type of the input they are bound to.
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
      'lib/base.dart': '''
abstract class Base {
  Object? inherited(Object? value) => value;
}
''',
      // Types the library of the template does not import.
      'lib/typed.dart': r'''
import 'dart:collection' as col;
import 'package:ngx_next/core.dart';
import 'callbacks.dart';

@Directive()
abstract class Generic<T> {
  @Input()
  List<T>? generic;
}

@Component(selector: 'typed-cmp', template: '', changeDetection: ChangeDetectionStrategy.eager)
class Typed extends Generic<int> {
  @Input()
  List<int> list = [3];
  @Input()
  Map<String, int>? map;
  @Input()
  List<double>? doubles;
  @Input()
  Map<String, int>? spread;
  @Input()
  Builder? builder;
  final signal = input<List<col.Queue<int>>>([], alias: 'signal');
  @Input()
  Object? any;
  String describe() => [list, map, doubles, spread, builder!('b'), signal(), generic, any].join(' ');
}
''',
      'lib/callbacks.dart': 'typedef Builder = String Function(String);',
      'lib/app.dart': r'''
import 'package:ngx_next/core.dart';
import 'base.dart';
import 'typed.dart';

@Component(selector: 'count-cmp', template: '', changeDetection: ChangeDetectionStrategy.eager)
class Count {
  int writes = 0;
  Object? last;
  @Input()
  set value(Object? value) {
    writes++;
    last = value;
  }

  // Types the parameters of the arrow function bound to it.
  @Input()
  set map(int Function(int) value) {
    writes++;
    last = value;
  }
}

@Component(
  selector: 'app-root',
  changeDetection: ChangeDetectionStrategy.eager,
  template: r"""
<count-cmp [value]="[...items, 1]"/>
<count-cmp [value]="{...entries, k: title}"/>
<count-cmp [value]="[...[1, 2], ...items]"/>
<count-cmp [value]="inherited"/>
<count-cmp [map]="(x) => x + offset"/>
<count-cmp [value]="{f: (x) => x}"/>
@for (item of items; track $index) { <count-cmp [map]="(x) => x * item + $index"/> }
{{ tick }}
<typed-cmp [list]="[]" [map]="{}" [doubles]="[1, 2]" [spread]="{...none}" [builder]="(x) => '$' + x" [signal]="[]" [generic]="[1]" [any]="{}"/>""",
  imports: [Count, Typed],
)
class App extends Base {
  @ViewChildren(Count)
  QueryList<Count>? counts;
  @ViewChild(Typed)
  Typed? typed;
  List<int> items = [5];
  Map<String, Object?> entries = {'j': 1};
  String title = 't';
  int offset = 10;
  int tick = 0;
  Map<String, int> none = {};
}
''',
      'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/app.ngx.dart';

void main() {
  final fixture = TestBed.createComponent(AppNgDef)..detectChanges();
  final app = fixture.componentInstance;
  void check() {
    app.tick++;
    fixture.changeDetectorRef.markForCheck();
    fixture.detectChanges();
    print([for (final c in app.counts!) c.writes]);
  }

  print(app.typed!.describe());
  check();
  check();
  app
    ..items = [7]
    ..title = 'u'
    ..offset = 20;
  check();
  final counts = app.counts!.toList();
  print([for (final i in [0, 1, 2]) counts[i].last]);
  print([for (final i in [4, 6]) (counts[i].last as int Function(int))(2)]);
}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  test('builds', () => expect(stats.diagnostics, isEmpty));

  test('the inputs are written when a part changes', () async {
    final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect((result.stdout as String).trim().split(RegExp('\r?\n')), [
      r'[] {} [1.0, 2.0] {} $b [] [1] {}',
      '[1, 1, 1, 1, 1, 1, 1]',
      '[1, 1, 1, 1, 1, 1, 1]',
      '[2, 2, 2, 1, 1, 1, 1]',
      '[[7, 1], {j: 1, k: u}, [1, 2, 7]]',
      // The functions read the members and variables when they are called.
      '[22, 14]',
    ]);
  });
}
