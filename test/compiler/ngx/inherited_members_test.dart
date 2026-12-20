// What the code generated for a template takes from declarations of other
// classes and libraries: members of superclasses and mixins, and the functions
// transforming inputs.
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
import 'package:ngx_next/core.dart';

typedef Alias = WritableSignal<int>;

abstract class State<T> {
  final count = signal(1);
  int plain = 2;
  String? nullable;
  late T generic;
  WritableSignal<int>? maybe;
  Alias alias = signal(3);
}

mixin Reader {
  int get size => _size;
  int _size = 4;
  set size(int value) => _size = value;
}

typedef Apply = int Function(int);

String describe(Apply apply) => apply(1).toString();

class BaseContext<T> {
  NonNullInTemplate<T>? item;
  NonNullInTemplate<T>? other;
}
''',
      'lib/app.dart': '''
import 'package:ngx_next/core.dart';
import 'base.dart';
import 'base.dart' as base;

@Component(selector: 'two-way', template: '')
class TwoWay {
  final value = model<Object?>(null);
}

@Component(selector: 'read-size', template: '')
class ReadSize with Reader {
  @override
  @Input()
  set size(int value) => super.size = value;

  @Input()
  set only(int value) {}
}

@Component(selector: 'transformed', template: '')
class Transformed {
  static int total(Map<String, num> values) => values.length;

  @Input('apply', false, describe)
  String apply = '';

  @Input('prefixed', false, base.describe)
  String prefixed = '';

  @Input('sum', false, Transformed.total)
  int sum = 0;
}

class ItemContext<T> extends BaseContext<T> {
  // Not marked, unlike the declaration it overrides.
  @override
  T? other;
}

@Directive(selector: '[item]')
class Item<T> {
  final item = input.required<T?>();
  static ItemContext<T> ngTemplateContextGuard<T>(Item<T> dir, Object? ctx) => ctx as ItemContext<T>;
}

@Component(
  selector: 'app-root',
  template: r"""
<two-way [(value)]="count"/>
<two-way [(value)]="plain"/>
<two-way [(value)]="nullable"/>
<two-way [(value)]="generic"/>
<two-way [(value)]="maybe"/>
<two-way [(value)]="alias"/>
<two-way [(value)]="own"/>
<transformed [apply]="(value) => value + 1" [prefixed]="(value) => -value" [sum]="{a: count()}"/>
<p *item="plain; item as item; other as other">{{ item + 1 }}{{ other }}</p>
""",
  imports: [TwoWay, Item, Transformed],
)
class App extends State<int> {
  WritableSignal<int>? own;
}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  String generated() => File('${dir.path}/lib/app.ngx.dart').readAsStringSync();

  test('builds code without analysis issues', () async {
    expect(stats.diagnostics, isEmpty);
    final result = await Process.run(Platform.resolvedExecutable, ['analyze', '--fatal-infos', 'lib'],
        workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  test('a two-way binding is unwrapped at run time only when its type is not known', () {
    final runtime = RegExp(r'ngx\.twoWayValue\([\w.]*?(\w+)\)').allMatches(generated()).map((m) => m[1]).toSet();
    expect(runtime, {'generic', 'maybe', 'alias', 'own'});
  });

  test('the context members of a superclass are not null in the template', () {
    expect(generated(), allOf(contains('.item!'), isNot(contains('.other!'))));
  });

  test('an input setter is read through an inherited getter', () {
    final read = RegExp(r'ReadSize\$readInput\(.*').firstMatch(generated())![0]!;
    expect(read, allOf(contains('instance.size'), isNot(contains('instance.only'))));
  });
}
