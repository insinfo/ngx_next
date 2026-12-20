// Diagnostics of AngularDart's `directiveTypes:` (those of ngcompiler's
// typed_reader_test.dart and `UnusedDirectiveTypeError`).
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  late Directory dir;
  late BuildStats stats;

  String component(String name, String types, {String directives = 'Generic, Plain, Modern'}) => '''
@Component(selector: '$name', template: '', directives: [$directives], directiveTypes: $types)
class ${name.toUpperCase()}<T> {}
''';

  setUpAll(() {
    dir = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'lib/modern.dart': '''
import 'package:ngx_next/core.dart';

@Directive(selector: '[modern]')
class Modern<T> {}
''',
      'lib/types.dart': '''
import 'package:ngx_next/compat/ngdart/angular.dart';

const elsewhere = [Typed<Object>()];
''',
      'lib/app.dart': '''
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'modern.dart';
import 'types.dart';

@Component(selector: 'generic', template: '')
class Generic<T> {}

@Component(selector: 'plain', template: '')
class Plain {}

class _Private {}

const here = [Typed<Generic<int>>()];

${component('ok', '[Typed<Generic<int>>(), Typed<Generic>.of([#T], on: "x")]')}
${component('constant', 'here')}
${component('raw', '[Typed<Generic>()]')}
${component('other', "['Generic']")}
${component('concrete', '[Typed<Plain>()]')}
${component('missing', '[Typed<Generic>.of([#X])]')}
${component('unsupported', '[Typed<Generic>.of([12])]')}
${component('nested', "[Typed<Generic>.of([Typed<List<int>>(on: 'x')])]")}
${component('private', '[Typed<Generic<_Private>>()]')}
${component('unused', '[Typed<Generic<int>>()]', directives: 'Plain')}
${component('modern', '[Typed<Modern<int>>()]')}
${component('imported', 'elsewhere')}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('are reported', () {
    final source = File('${dir.path}/lib/app.dart').readAsStringSync();
    final found = {
      for (final d in stats.diagnostics)
        RegExp(r"selector: '(\w+)'").allMatches(source.substring(0, d.offset)).last[1]!: '${d.code}: ${d.message}',
    };
    expect(stats.diagnostics, hasLength(found.length), reason: stats.diagnostics.join('\n'));
    expect(found, {
      'other': 'NG1010: Expected an expression of type "Typed"',
      'concrete':
          'NG2012: Expected a generic type to be used as a type argument of "Typed", but "Plain" is not generic',
      'missing': 'NG1010: Attempted to flow a type parameter "X", but "MISSING" declares no such generic type parameter',
      'unsupported': 'NG1010: Expected a type argument of "Typed" to be a "Symbol", a "Type" or a "Typed"',
      'nested': 'NG1010: The "on" argument is only supported on the root "Typed" of a "Typed" expression',
      'private': allOf(startsWith("NGX0002: '_Private' is private"), contains('directiveTypes of PRIVATE')),
      'unused': 'NG2012: Entry in "directiveTypes" missing corresponding entry in "directives" for "Generic"',
      'modern': 'NG2012: "Modern" cannot be typed by "directiveTypes": it is not an AngularDart directive',
      'imported': 'NG1010: The entries of directiveTypes must be written in the library of IMPORTED',
    });
  });
}
