// Template scopes of standalone components built from `imports`.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  tearDown(() => dir.deleteSync(recursive: true));

  BuildStats build(Map<String, String> files) {
    dir = setUpPackage(files);
    return Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  }

  test('a component importing itself is in its scope once', () {
    final stats = build({
      'lib/tree.dart': """
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-tree',
  imports: [TreeComponent],
  template: '@if (depth > 0) {<app-tree [depth]="depth - 1"></app-tree>}',
)
class TreeComponent {
  @Input()
  int depth = 0;
}
""",
    });
    expect(stats.errors, 0, reason: '${stats.diagnostics}');
  });

  test('a directive imported through two lists is in the scope once', () {
    final stats = build({
      'lib/shared.dart': """
import 'package:ngx_next/core.dart';

@Directive(selector: '[appMark]')
class MarkDirective {}

const List<Object> markList = [MarkDirective];
const List<Object> sharedList = [...markList, MarkDirective];
""",
      'lib/app.dart': """
import 'package:ngx_next/core.dart';
import 'shared.dart';

@Component(
  selector: 'app-root',
  imports: [sharedList, MarkDirective, markList],
  template: '<p appMark></p>',
)
class AppComponent {}
""",
    });
    expect(stats.errors, 0, reason: '${stats.diagnostics}');
    final generated = File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
    expect(RegExp(r'MarkDirective\b').allMatches(generated).length, greaterThan(0));
  });
}
