// The names the generated code uses (import prefixes, the component instance,
// the variables of `@for`) and the ones of the sources do not capture each
// other.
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
import 'dart:core' as core;
import 'dart:core';
import 'package:ngx_next/core.dart';

@Directive()
class Base {
  @Input(null, false, core.Uri.encodeComponent)
  String? name;
}
''',
      'lib/lazy.dart': '''
import 'package:ngx_next/core.dart';

@Component(selector: 'lazy-cmp', template: 'lazy')
class Lazy {}
''',
      // A `dart:` name of another library and a deferred library, which both
      // need an import prefix.
      'lib/deferred.dart': '''
import 'package:ngx_next/core.dart';
import 'base.dart';
import 'lazy.dart';

@Component(selector: 'deferred-cmp', template: '{{ name }}@defer (on immediate) { <lazy-cmp/> }', imports: [Lazy])
class DeferredCmp extends Base {}
''',
      'lib/arrows.dart': r'''
import 'package:ngx_next/core.dart';

@Component(
  selector: 'arrows-cmp',
  template: r"""
{{ apply((ctx, y) => ctx + y + items.length) }}
@for (item of items; track item) {
  {{ apply((index, count) => index + count + $index * 10 + $count * 100) }}
  {{ apply((is, _x) => is + _x + item) }}
}
""",
)
class Arrows {
  final items = [1, 2];
  num apply(num Function(num, num) f) => f(1000, 2000);
}
''',
      'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/arrows.ngx.dart';
import 'package:fixture/deferred.ngx.dart';

void main() {
  final arrows = TestBed.createComponent(ArrowsNgDef)..detectChanges();
  print(textContentOf(arrows.nativeElement).trim().split(RegExp(r'\\s+')).join(' '));
  final deferred = TestBed.createComponent(DeferredCmpNgDef);
  deferred.componentRef.setInput('name', 'a b');
  deferred.detectChanges();
  print(textContentOf(deferred.nativeElement));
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
      '3002 3200 3001 3210 3002',
      'a%20b',
    ]);
  });
}
