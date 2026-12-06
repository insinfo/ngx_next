// Code splitting of `@defer` dependencies: which dependencies the generated
// library imports `deferred as` (ngtsc's DeferredSymbolTracker rule) and the
// dependency functions of the blocks.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

const _lazy = """
import 'package:ngx_next/core.dart';

@Component(selector: 'lazy-cmp', template: 'lazy')
class Lazy {}

@Component(selector: 'other-cmp', template: 'other')
class Other {}

@Pipe('up')
class UpPipe {
  String transform(String v) => v.toUpperCase();
}

const List<Object> lazyList = [Lazy];

const String helper = 'h';
""";

const _second = """
import 'package:ngx_next/core.dart';

@Component(selector: 'second-cmp', template: 'second')
class Second {}
""";

void main() {
  late Directory dir;
  tearDown(() => dir.deleteSync(recursive: true));

  /// Builds a package with lib/lazy.dart, lib/second.dart and lib/app.dart
  /// (its [imports] directives, a component importing [deps] with
  /// [template], and [extra] code) and returns the generated app library.
  String build(String template,
      {String imports = "import 'lazy.dart';", String deps = 'Lazy', String extra = '', Map<String, String>? files}) {
    dir = setUpPackage({
      'lib/lazy.dart': _lazy,
      'lib/second.dart': _second,
      'lib/app.dart': """
import 'package:ngx_next/core.dart';
$imports

@Component(
  selector: 'app-root',
  imports: [$deps],
  template: r'''$template''',
)
class App {}
$extra
""",
      ...?files,
    });
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    expect(stats.errors, 0, reason: '${[for (final d in stats.diagnostics) d.message]}');
    return File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
  }

  void expectDeferred(String code, {String uri = 'lazy', String prefix = '_ngxd0'}) {
    expect(code, contains("import 'package:fixture/$uri.ngx.dart' deferred as $prefix;"));
    expect(code, contains('$prefix.loadLibrary().then((_) => $prefix.ngxInit())'));
  }

  void expectEager(String code) {
    expect(code, isNot(contains(' deferred as ')));
    expect(code, isNot(contains('dependencyResolverFn')));
  }

  test('a dependency only used by a @defer block is loaded by it', () {
    final code = build('@defer { <lazy-cmp></lazy-cmp> }');
    expectDeferred(code);
    expect(code, contains('dependencyResolverFn: () => [_ngxd0.loadLibrary().then((_) => _ngxd0.ngxInit())]'));
    expect(code, contains('_ngxd0.LazyNgDef'));
    // Not registered at startup.
    expect(code.substring(code.indexOf('void ngxInit()')), isNot(contains('_ngxd0')));
  });

  test('through a prefixed import', () {
    final code = build('@defer { <lazy-cmp></lazy-cmp> {{ "a" | up }} }',
        imports: "import 'lazy.dart' as w;", deps: 'w.Lazy, w.UpPipe');
    expectDeferred(code);
    expect(code, contains('_ngxd0.LazyNgDef'));
    expect(code, contains('_ngxd0.UpPipeNgPipe'));
  });

  test('a prefix used by the code of the library is eager', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }',
        imports: "import 'lazy.dart' as w;", deps: 'w.Lazy', extra: 'final h = w.helper;'));
  });

  test('another name of the import used by the code of the library makes it eager', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', extra: 'final h = helper;'));
  });

  test('a reference in a string interpolation counts', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', extra: r"final s = 'is ${helper}';"));
    dir.deleteSync(recursive: true);
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', extra: r"final s = 'is $helper';"));
  });

  test('a type annotation counts (conservative)', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', extra: 'Lazy? last;'));
  });

  test('member accesses and other prefixes do not count', () {
    final code = build('@defer { <lazy-cmp></lazy-cmp> }',
        imports: "import 'lazy.dart' show Lazy;\nimport 'second.dart' as s;",
        extra: 'final x = s.Second;\nfinal y = x.helper;');
    expectDeferred(code);
  });

  test('show / hide restrict the names of an import', () {
    // `helper` comes from another import of the same library.
    final code = build('@defer { <lazy-cmp></lazy-cmp> }',
        imports: "import 'lazy.dart' show Lazy;\nimport 'lazy.dart' as h show helper;", extra: 'final v = h.helper;');
    expectDeferred(code);
    dir.deleteSync(recursive: true);
    final hidden = build('@defer { <lazy-cmp></lazy-cmp> }',
        imports: "import 'lazy.dart' hide helper;\nimport 'lazy.dart' as h show helper;", extra: 'final v = h.helper;');
    expectDeferred(hidden);
  });

  test('a name imported twice is eager', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', imports: "import 'lazy.dart';\nimport 'lazy.dart' show Lazy;"));
  });

  test('a dependency also used outside of @defer blocks is eager', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> } <lazy-cmp></lazy-cmp>'));
  });

  test('@placeholder, @loading and @error blocks are eager', () {
    expectEager(build('@defer { a } @placeholder { <lazy-cmp></lazy-cmp> }'));
    dir.deleteSync(recursive: true);
    expectEager(build('@defer { a } @loading { <lazy-cmp></lazy-cmp> }'));
    dir.deleteSync(recursive: true);
    expectEager(build('@defer { a } @error { <lazy-cmp></lazy-cmp> }'));
  });

  test('another component of the library using it eagerly keeps it eager', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', extra: """
@Component(selector: 'eager-cmp', imports: [Lazy], template: '<lazy-cmp></lazy-cmp>')
class Eager {}
"""));
  });

  test('two components deferring it both load it', () {
    final code = build('@defer { <lazy-cmp></lazy-cmp> }', extra: """
@Component(selector: 'also-cmp', imports: [Lazy], template: '@defer (on immediate) { <lazy-cmp></lazy-cmp> }')
class Also {}
""");
    expectDeferred(code);
    expect(RegExp(r'dependencyResolverFn: \(\) => \[_ngxd0').allMatches(code), hasLength(2));
  });

  test('importable arrays and directives of the same library are eager', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', deps: 'lazyList'));
    dir.deleteSync(recursive: true);
    expectEager(build('@defer { <local-cmp></local-cmp> }', deps: 'Local', extra: """
@Component(selector: 'local-cmp', template: 'local')
class Local {}
"""));
  });

  test('a dependency listed directly and through an array is eager', () {
    expectEager(build('@defer { <lazy-cmp></lazy-cmp> }', deps: 'Lazy, lazyList'));
  });

  test('each block loads the libraries of its own dependencies', () {
    final code = build(
        '@defer { <lazy-cmp></lazy-cmp> @defer (on immediate) { <second-cmp></second-cmp> } } '
        '@defer (on immediate) { <other-cmp></other-cmp> <second-cmp></second-cmp> }',
        imports: "import 'lazy.dart';\nimport 'second.dart';",
        deps: 'Lazy, Other, Second');
    expect(code, contains("import 'package:fixture/lazy.ngx.dart' deferred as _ngxd"));
    expect(code, contains("import 'package:fixture/second.ngx.dart' deferred as _ngxd"));
    final lazy = RegExp(r"lazy\.ngx\.dart' deferred as (_ngxd\d)").firstMatch(code)![1]!;
    final second = RegExp(r"second\.ngx\.dart' deferred as (_ngxd\d)").firstMatch(code)![1]!;
    String load(String p) => '$p.loadLibrary().then((_) => $p.ngxInit())';
    final fns = [for (final m in RegExp(r'dependencyResolverFn: \(\) => \[([^\]]*)\]').allMatches(code)) m[1]!];
    // The outer block loads lazy.dart only (the nested block loads its own),
    // the last one both libraries, once each.
    final both = [lazy, second]..sort();
    expect(fns, unorderedEquals([load(lazy), load(second), both.map(load).join(', ')]));
  });
}
