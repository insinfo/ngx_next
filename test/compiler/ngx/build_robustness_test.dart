// Sources that once stopped the build with an exception.
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/language_service/api.dart';
import 'package:ngx_next/src/language_service/language_service.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  late Directory dir;
  tearDown(() => dir.deleteSync(recursive: true));

  test('the attribute operators of AngularDart, with host bindings and in components', () {
    const template = '<b fim="xz"></b>';
    dir = setUpPackage({
      'lib/a.dart': """
import 'package:ngx_next/compat/ngdart/angular.dart';

@Directive(selector: r'[fim\$=z]')
class Fim {
  @HostBinding('title')
  String get title => 'x';
  @HostBinding('attr.href')
  String get href => 'x';
}

@Component(selector: r'a-c[fim\$=z]', template: '$template', directives: [Fim])
class Ac {}

@Component(selector: 'a-d', template: '<a-c fim="z"></a-c>', directives: [Ac])
class Ad {}
""",
    });
    expect(Builder(BuildOptions(root: dir)).build().errors, 0);
    final code = File('${dir.path}/lib/a.ngx.dart').readAsStringSync();
    expect(RegExp(r'\bFim\(\)').allMatches(code), isNotEmpty);

    final path = File('${dir.path}/lib/a.dart').path;
    final service = NgxLanguageServiceImpl(dir.path);
    final lines = File(path).readAsStringSync().split('\n');
    final line = lines.indexWhere((l) => l.contains(template));
    final at = LsPosition(line, lines[line].indexOf(template) + '<b f'.length);
    final found = [for (final l in service.getDefinition(path, at)) lines[l.range.start.line]];
    expect(found, contains(contains('class Fim')));
  });

  test('a stylesheet that is not UTF-8', () {
    dir = setUpPackage({
      'lib/b.dart': """
import 'package:ngx_next/core.dart';

@Component(selector: 'b-x', template: 'x', styleUrl: 'b.css')
class B {}
""",
      'lib/b.css': "@import './latin1.css';\n",
    });
    File('${dir.path}/lib/latin1.css').writeAsBytesSync([...'.a { content: "caf'.codeUnits, 0xE9, ...'"; }\n'.codeUnits]);
    expect(Builder(BuildOptions(root: dir)).build().errors, 0);
    expect(File('${dir.path}/lib/b.ngx.dart').readAsStringSync(), contains(r'caf\\fffd'));
  });
}
