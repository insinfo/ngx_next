// The change detection of a component without `changeDetection`: OnPush, as in
// Angular 22, eager with `defaultChangeDetection: eager` in ngx.json, and
// always checked in the AngularDart dialect, as in ngdart.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

const _components = r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'unset-x', template: '')
class Unset {}

@Component(selector: 'eager-x', template: '', changeDetection: ChangeDetectionStrategy.eager)
class Eager {}

@Component(selector: 'on-push-x', template: '', changeDetection: ChangeDetectionStrategy.onPush)
class OnPush {}
""";

const _compat = r"""
import 'package:ngx_next/compat/ngdart/angular.dart';

@Component(selector: 'compat-x', template: '')
class Compat {}
""";

void main() {
  late Directory dir;
  tearDown(() => dir.deleteSync(recursive: true));

  /// Whether the definition of each component is OnPush, by class name.
  Map<String, bool> build(Map<String, Object?>? config) {
    dir = setUpPackage({
      'lib/a.dart': _components,
      'lib/compat.dart': _compat,
      if (config != null) 'ngx.json': jsonEncode(config),
    });
    final options = BuildOptions(root: dir, extendedDiagnostics: loadExtendedDiagnostics(dir.path));
    expect(Builder(options).build().errors, 0);
    final code = [
      File('${dir.path}/lib/a.ngx.dart').readAsStringSync(),
      File('${dir.path}/lib/compat.template.dart').existsSync()
          ? File('${dir.path}/lib/compat.template.dart').readAsStringSync()
          : '',
      File('${dir.path}/lib/compat.ngx.dart').readAsStringSync(),
    ].join('\n');
    bool onPush(String name) {
      final start = code.indexOf('const ${name}NgDef = ');
      expect(start, isNot(-1), reason: name);
      final end = code.indexOf(');', start);
      return code.substring(start, end).contains('onPush: true');
    }

    return {for (final name in ['Unset', 'Eager', 'OnPush', 'Compat']) name: onPush(name)};
  }

  test('a component without changeDetection is OnPush', () {
    expect(build(null), {'Unset': true, 'Eager': false, 'OnPush': true, 'Compat': false});
  });

  test('defaultChangeDetection: eager keeps the former default', () {
    expect(build({'defaultChangeDetection': 'eager'}), {'Unset': false, 'Eager': false, 'OnPush': true, 'Compat': false});
    expect(build({'defaultChangeDetection': 'onPush'}), {'Unset': true, 'Eager': false, 'OnPush': true, 'Compat': false});
  });

  test('defaultChangeDetection takes onPush or eager', () {
    dir = setUpPackage({'ngx.json': jsonEncode({'defaultChangeDetection': 'default'})});
    expect(() => loadExtendedDiagnostics(dir.path),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('onPush or eager'))));
  });

  test('a configuration may set it', () {
    dir = setUpPackage({
      'ngx.json': jsonEncode({
        'configurations': {
          'legacy': {'defaultChangeDetection': 'eager'},
        },
      }),
    });
    expect(loadExtendedDiagnostics(dir.path).eagerByDefault, isFalse);
    expect(loadExtendedDiagnostics(dir.path, configurations: ['legacy']).eagerByDefault, isTrue);
  });
}
