// Port of angular/packages/core/test/acceptance/attach_source_locations_spec.ts
// and of the `enableTemplateSourceLocations` case of ngtsc.
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/compiler/ngx/extended_diagnostics.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

const _source = r"""
import 'package:ngx_next/core.dart';

@Directive(selector: '[data-ng-source-location]')
class Dir {}

@Component(selector: 'inline', imports: [Dir], template: '''
  <div>
    <span>
      @if (true) {
        <strong>Hello</strong>
      }
    </span>
    <i data-ng-source-location="pre-existing"></i>
  </div>
''')
class Inline {}

@Component(selector: 'external', templateUrl: 'templates/external.html')
class External {}
""";

const _template = '<p>\n  <b></b></p>';

void main() {
  late Directory dir;
  setUpAll(() => dir = setUpPackage({'lib/app.dart': _source, 'lib/templates/external.html': _template}));
  tearDownAll(() => dir.deleteSync(recursive: true));

  String build(ExtendedDiagnosticsOptions options) {
    final stats = Builder(BuildOptions(
            root: dir, dirs: const ['lib'], printDiagnostics: false, useCache: false, extendedDiagnostics: options))
        .build();
    expect(stats.diagnostics.where((d) => d.isError), isEmpty);
    return File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
  }

  String attribute(String path, String text, String tag) {
    final offset = text.indexOf(tag);
    final before = text.substring(0, offset);
    final line = '\n'.allMatches(before).length;
    return "'data-ng-source-location', '$path@o:$offset,l:$line,c:${offset - before.lastIndexOf('\n') - 1}'";
  }

  test('should attach the source location to DOM nodes', () {
    final code = build(const ExtendedDiagnosticsOptions(enableTemplateSourceLocations: true));
    for (final tag in ['<div>', '<span>', '<strong>']) {
      expect(code, contains(attribute('lib/app.dart', _source, tag)));
    }
    for (final tag in ['<p>', '<b>']) {
      expect(code, contains(attribute('lib/templates/external.html', _template, tag)));
    }
    expect('@o:'.allMatches(code), hasLength(5));
  });

  test('should not match directives on the attribute, nor overwrite a pre-existing one', () {
    final code = build(const ExtendedDiagnosticsOptions(enableTemplateSourceLocations: true));
    // Only the element of the template that has the attribute.
    expect('Dir>(Dir)'.allMatches(code).length + 'registerDirectiveFactory(Dir'.allMatches(code).length, lessThan(3));
    expect(code, contains("'data-ng-source-location', 'pre-existing'"));
    expect('pre-existing'.allMatches(code),
        hasLength('pre-existing'.allMatches(build(const ExtendedDiagnosticsOptions())).length));
  });

  test('is off by default, and read from ngx.json', () {
    expect(build(const ExtendedDiagnosticsOptions()), isNot(contains('@o:')));
    final config = File('${dir.path}/ngx.json');
    addTearDown(config.deleteSync);
    ExtendedDiagnosticsOptions load(String json, [List<String> configurations = const []]) {
      config.writeAsStringSync(json);
      return loadExtendedDiagnostics(dir.path, configurations: configurations);
    }

    expect(load('{}').enableTemplateSourceLocations, isFalse);
    const development = '{"configurations": {"development": {"enableTemplateSourceLocations": true}}}';
    expect(load(development).enableTemplateSourceLocations, isFalse);
    expect(load(development, ['development']).enableTemplateSourceLocations, isTrue);
    expect(load(development, ['development']).cacheKey, isNot(load('{}').cacheKey));
    expect(() => load('{"enableTemplateSourceLocations": 1}'), throwsFormatException);
  });
}
