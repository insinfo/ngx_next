// NGX0006: ngx only compiles classes, and says so when something else has one
// of its annotations.
import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

List<String> _check(String source, {String imports = "import 'package:ngx_next/core.dart';"}) {
  final dir = setUpPackage({'lib/a.dart': '$imports\n$source'});
  addTearDown(() => dir.deleteSync(recursive: true));
  final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  return [
    for (final d in stats.diagnostics)
      '${d.isError ? 'error' : 'warning'} ${d.code} ${d.library.source.substring(d.offset, d.end)}: ${d.message}'
  ];
}

void main() {
  const only = 'Only classes can have it.';
  const cases = {
    "@Component(selector: 'a', template: '') enum A { x }": "@Component has no effect on the enum 'A'. $only",
    "@Directive(selector: '[a]') mixin A {}": "@Directive has no effect on the mixin 'A'. $only",
    '@Injectable() extension type A(int value) {}': "@Injectable has no effect on the extension type 'A'. $only",
    "@Pipe('a') extension A on int {}": "@Pipe has no effect on the extension 'A'. $only",
    "@Pipe('a') extension on int {}": '@Pipe has no effect on the extension. $only',
    "class B {}\nmixin C {}\nmixin D {}\n@Component(selector: 'a', template: '') class A = B with C, D;":
        "@Component has no effect on the mixin application 'A'. Declare it with a body: 'class A extends B with C, D {}'.",
  };
  cases.forEach((source, message) {
    test(message, () {
      final annotation = source.split('\n').last;
      final end = annotation.indexOf(')') + 1;
      expect(_check(source), ['warning NGX0006 ${annotation.substring(0, end)}: $message']);
    });
  });

  test('not the annotations of other packages, nor classes', () {
    expect(
        _check("class Component {\n  const Component();\n}\n@Component()\nenum A { x }\n",
            imports: "import 'package:ngx_next/core.dart' as ng;"),
        isEmpty);
    expect(_check('@Injectable()\nmixin class A {}\n@deprecated\nenum B { x }\n'), isEmpty);
  });
}
