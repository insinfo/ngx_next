// Compilation of `@boundary` / `@error` and `@content` blocks: generated
// code shape, template diagnostics and parse errors (r3_boundaries).
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  tearDown(() => dir.deleteSync(recursive: true));

  BuildStats build(String template, {String members = ''}) {
    dir = setUpPackage({
      'lib/app.dart': """
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-root',
  template: r'''$template''',
)
class AppComponent {
  bool isChart(Object e) => e is StateError;
  String render() => '';
$members
}
""",
    });
    return Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  }

  String generated() => File('${dir.path}/lib/app.ngx.dart').readAsStringSync();

  List<String> messages(BuildStats stats) => [for (final d in stats.diagnostics) d.message];

  test('a @boundary compiles to a BoundaryContainer selecting its branch in the update pass', () {
    final stats = build('''
@boundary {
  {{ render() }}
} @error (let err; r = \$reset; when isChart(err)) {
  Chart: {{ err }} <button (click)="r()">retry</button>
} @error {
  Error: {{ \$error }} <button (click)="\$reset()">retry</button>
}''');
    expect(stats.errors, 0, reason: '${stats.diagnostics}');
    final code = generated();
    expect(code, contains('ngx.BoundaryContainer('));
    expect(code, contains('extends ngx.BoundaryErrorView<'));
    // Branch 0 is the main content, then the `when` chain, then the
    // unconditional block; `when` reads the caught error.
    expect(code, matches(RegExp(r'_c\d+\.update\(_c\d+\.error == null \? 0 : '
        r'\(ctx\.isChart\(_c\d+\.caughtError\) \? 1 : 2\)\);')));
    expect(code, contains(r'context.$error'));
    expect(code, contains(r'context.$reset'));
  });

  test('without an unconditional @error block, unmatched errors select no branch', () {
    final stats = build('@boundary { {{ render() }} } @error (when isChart(\$error)) { chart }');
    expect(stats.errors, 0, reason: '${stats.diagnostics}');
    expect(generated(), matches(RegExp(r'\? 1 : -1\)\);')));
  });

  test('@content blocks are only valid under foreign components (NG8026)', () {
    final stats = build('<div>@content (header) { projected }</div>');
    expect(stats.diagnostics.map((d) => d.code), contains('NG8026'), reason: '${messages(stats)}');
    expect(messages(stats), contains('@content blocks are only valid as direct children of foreign components.'));
  });

  group('parse errors', () {
    void expectError(String template, String message) {
      final stats = build(template);
      expect(stats.errors, greaterThan(0));
      expect(messages(stats).join('\n'), contains(message));
    }

    test('@boundary parameters', () {
      expectError('@boundary (foo) { a } @error { b }', '@boundary block cannot have parameters');
    });

    test('unknown @error parameters', () {
      expectError('@boundary { a } @error (foo) { b }', 'Unrecognized @error block parameter "foo"');
    });

    test('unknown context variables', () {
      expectError(r'@boundary { a } @error (let e = $index) { b }',
          r'Unknown context variable "$index". Only "$error" and "$reset" are allowed');
    });

    test('duplicate let variables', () {
      expectError(r'@boundary { a } @error (let e, e = $reset) { b }', 'Duplicate "let" parameter variable "e"');
    });

    test('several when expressions', () {
      expectError(r'@boundary { a } @error (when isChart($error); when isChart($error)) { b }',
          '@error block can only have one "when" expression');
    });

    test('several unconditional @error blocks', () {
      expectError('@boundary { a } @error { b } @error { c }',
          '@boundary block can only have one unconditional @error block');
    });

    test('an unconditional @error block that is not the last one', () {
      expectError(r'@boundary { a } @error { b } @error (when isChart($error)) { c }',
          'Unconditional @error block must be the last @error block in the boundary chain');
    });

    test('an @error block without @boundary or @defer', () {
      expectError('<div></div> @error { b }', '@error block can only be used after an @defer or @boundary block');
    });
  });
}
