// Generic classes and what directives inherit from them: the type parameters
// of a superclass stand for the type arguments its subclass gives it, in
// injected types and in the inputs the type arguments are inferred from.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  group('valid', () {
    late Directory dir;
    late BuildStats stats;

    setUpAll(() {
      dir = setUpPackage({
        'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
        'lib/types.dart': '''
import 'package:ngx_next/core.dart';

@Injectable(providedIn: 'root')
class Service {
  final name = 'service';
}

class Missing {}

class Box<T> {
  Box(this.value);
  final T value;
}
''',
        // The subclasses do not import what these name.
        'lib/base.dart': '''
import 'package:ngx_next/core.dart';
import 'types.dart';

abstract class Injected<A, S> {
  Injected(this.service);
  final S service;
}

abstract class Middle<S> extends Injected<int, S> {
  Middle(super.service, {this.missing});
  final Missing? missing;
}

abstract class Named {
  Named(Missing other) : service = null, missing = other;
  Named.named(this.service, this.missing);
  final Service? service;
  final Missing? missing;
}

@Directive()
abstract class Values<V> {
  @Input()
  V? value;
  @Input()
  Box<V>? box;
  final sig = input<V?>(null);
}

@Directive()
abstract class Lists<E> extends Values<List<E>> {}

@Directive()
abstract class Redeclared {
  final sig = input(1);
  final both = model(1);
  final event = output<int>();
  final query = viewChild<Object?>('a');
  @Input('alias')
  String? first;
}
''',
        'lib/app.dart': r'''
import 'package:ngx_next/core.dart';
import 'base.dart';
import 'types.dart' show Service;
import 'types.dart' as t show Box;

@Component(selector: 'injected-cmp', template: '{{ service.name }} {{ missing }}')
class InjectedCmp extends Middle<Service> {
  InjectedCmp(super.service, {super.missing});
}

@Component(selector: 'named-cmp', template: '{{ service?.name }} {{ missing }}')
class NamedCmp extends Named {
  NamedCmp(super.service, super.missing) : super.named();
}

@Component(selector: 'lists-cmp', template: '{{ describe() }}')
class ListsCmp<T> extends Lists<T> {
  @Input()
  T? own;
  String describe() => '$T $value ${box?.value} ${sig()} $own';
}

@Component(selector: 'redeclared-cmp', template: '<i #b></i>{{ sig() }} {{ both() }} {{ first }} {{ second }} {{ query() != null }}')
class RedeclaredCmp extends Redeclared {
  @override
  final sig = input(2);
  @override
  final both = model(2);
  @override
  final event = output<int>();
  @override
  final query = viewChild<Object?>('b');
  @Input('alias')
  String? second;
}

@Component(
  selector: 'app-root',
  template: r"""
<injected-cmp/>|<named-cmp/>|<lists-cmp [value]="list" [box]="box" [sig]="list" [own]="1"/>|<lists-cmp [box]="box"/>|<redeclared-cmp [sig]="3" [(both)]="four" alias="x" (event)="four = $event"/>""",
  imports: [InjectedCmp, NamedCmp, ListsCmp, RedeclaredCmp],
)
class App {
  final List<int> list = [1];
  final box = t.Box<List<int>>([2]);
  int four = 4;
}
''',
        'lib/sorted.dart': r'''
import 'package:ngx_next/core.dart';

@Component(selector: 'sorted-cmp', template: '@for (item of sorted; track item) {{{ item }}}{{ describe() }}')
class Sorted<T extends Comparable<T>, U> {
  @Input()
  List<T> items = [];
  @Input()
  U? other;
  List<T> get sorted => [...items]..sort();
  String describe() => ' $T $U';
}

@Directive(selector: '[largest]', host: {'[title]': 'title'})
class Largest<T extends Comparable<T>> {
  @Input()
  T? largest;
  String get title => '$T';
}

@Component(
  selector: 'app-sorted',
  template: """<sorted-cmp [items]="names"/>|<sorted-cmp [other]="1"/>|<sorted-cmp/><p [largest]="name"></p><p largest="b"></p>""",
  imports: [Sorted, Largest],
)
class AppSorted {
  final names = ['b', 'a'];
  final name = 'n';
}
''',
        'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/app.ngx.dart';
import 'package:fixture/sorted.ngx.dart';

void main() {
  final app = TestBed.createComponent(AppNgDef)..detectChanges();
  print(textContentOf(app.nativeElement));
  final sorted = TestBed.createComponent(AppSortedNgDef)..detectChanges();
  print(textContentOf(sorted.nativeElement));
  print([for (final p in querySelectorAll(sorted.nativeElement, 'p')) attributeOf(p, 'title')]);
}
''',
      });
      stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    });

    tearDownAll(() => dir.deleteSync(recursive: true));

    test('builds', () => expect(stats.diagnostics, isEmpty));

    test('the generated code runs', () async {
      final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect((result.stdout as String).trim().split(RegExp('\r?\n')), [
        'service |service |int [1] [2] [1] 1|int null [2] null null|3 4  x true',
        'ab String dynamic| Never dynamic| Never dynamic',
        '[String, String]',
      ]);
    });
  });

  test('parameters whose type is no token are reported', () {
    final dir = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'lib/a.dart': '''
import 'package:ngx_next/core.dart';

@Directive(selector: '[a]')
class A<T> {
  A(this.value);
  final T value;
}

@Directive(selector: '[b]')
class B {
  B(this.callback);
  final Future<void> Function(int)? callback;
}

@Directive(selector: '[c]')
class C {
  C((int, String) record);
}
''',
    });
    addTearDown(() => dir.deleteSync(recursive: true));
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    expect([
      for (final d in stats.diagnostics) '${d.code} ${d.message.split('.').first}',
    ], [
      "NG2003 No suitable injection token for parameter 'value' of 'A'",
      "NG2003 No suitable injection token for parameter 'callback' of 'B'",
      "NG2003 No suitable injection token for parameter 'record' of 'C'",
    ]);
  });
}
