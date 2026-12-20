// Generated code lives in a separate library: source copied into it may only
// name public declarations (NGX0002), and it imports what the source library
// imports.
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  test('private names in copied sources are reported', () {
    final dir = setUpPackage({
      'lib/a.dart': r"""
import 'package:ngx_next/core.dart';

class _Service {}

class Service {
  static const _token = InjectionToken<String>('t');
  static const token = _token;
}

const _provider = ValueProvider(Service, null);
const publicProvider = ValueProvider(String, 'x');
String _upper(String v) => v.toUpperCase();

@Component(
  selector: 'a-cmp',
  template: '',
  providers: [_provider, publicProvider, FactoryProvider(Object, _factory)],
  viewProviders: [ValueProvider(int, 1)],
)
class A {
  A(_Service service, @Inject(Service._token) String token);

  @Input('x', false, _upper)
  String x = '';

  // A closure parameter is local to the closure: not a library member.
  @Input('y', false, (_value) => '$_value')
  String y = '';
}

Object _factory() => Object();
""",
    });
    addTearDown(() => dir.deleteSync(recursive: true));
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    final messages = [
      for (final d in stats.diagnostics)
        if (d.code == 'NGX0002') d.message
    ];
    expect(messages, unorderedEquals([
      "'_Service' is private to its library and cannot be used in the constructor dependencies of A: "
          'ngx generates the definition of A in a separate library',
      "'_token' is private to its library and cannot be used in the constructor dependencies of A: "
          'ngx generates the definition of A in a separate library',
      "'_upper' is private to its library and cannot be used in the input transform of A: "
          'ngx generates the definition of A in a separate library',
      "'_provider' is private to its library and cannot be used in the providers of A: "
          'ngx generates the definition of A in a separate library',
      "'_factory' is private to its library and cannot be used in the providers of A: "
          'ngx generates the definition of A in a separate library',
    ]), reason: '${stats.diagnostics}');
  });

  test('a name imported from two libraries is reported', () {
    const directive = '''
import 'package:ngx_next/core.dart';

@Directive(selector: '[a]')
class Dir {}
''';
    final dir = setUpPackage({
      'lib/one.dart': directive,
      'lib/two.dart': directive,
      'lib/a.dart': '''
import 'package:ngx_next/core.dart';
import 'one.dart';
import 'two.dart';

@Component(selector: 'a-cmp', template: '', imports: [Dir])
class A {}

@Component(selector: 'b-cmp', template: '', schemas: [Dir])
class B {}
''',
    });
    addTearDown(() => dir.deleteSync(recursive: true));
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    expect(stats.errors, isPositive);
    expect(stats.diagnostics.map((d) => d.message), contains(startsWith("'Dir' is imported from both ")));
  });

  test('the imports are copied without their metadata', () {
    // Without a `library` directive, the annotations of the first import are
    // the library's (package:test's `@TestOn`): they do not apply to the
    // generated library.
    final dir = setUpPackage({
      'test/a_test.dart': r'''
@TestOn('browser')
@Timeout(Duration(seconds: 60))
import 'package:ngx_next/core.dart';
import 'package:test/test.dart';

@Component(selector: 'a-cmp', template: '')
class A {}

void main() {}
''',
    });
    addTearDown(() => dir.deleteSync(recursive: true));
    final stats = Builder(BuildOptions(root: dir, dirs: const ['test'], printDiagnostics: false)).build();
    expect(stats.diagnostics, isEmpty);
    final generated = File('${dir.path}/test/a_test.ngx.dart').readAsStringSync();
    expect(generated, contains("\nimport 'package:ngx_next/core.dart';\n"));
    expect(generated, isNot(contains('@TestOn')));
    expect(generated, isNot(contains('@Timeout')));
  });
}
