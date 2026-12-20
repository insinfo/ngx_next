// Constants in the metadata of directives and pipes (ngtsc's partial
// evaluator): names, concatenations, interpolations and lists, of any
// library. What is no constant is reported, not ignored.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  BuildStats build(Map<String, String> files) {
    final dir = setUpPackage({'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n', ...files});
    addTearDown(() => dir.deleteSync(recursive: true));
    return Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  }

  test('are evaluated', () async {
    final dir = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'lib/names.dart': r'''
import 'package:ngx_next/core.dart';

const prefix = 'fx';
const card = '$prefix-card';
const click = 'click';

abstract final class Names {
  static const item = prefix + '-' 'item';
  static const title = 'cardTitle';
}

@Directive(selector: '[marked]', host: {Marked.attribute: 'yes'})
class Marked {
  static const attribute = 'data-marked';
}

const composed = [Marked];
const styles = ['b { color: red }'];
''',
      'lib/app.dart': r'''
import 'package:ngx_next/core.dart';
import 'names.dart' as names;
import 'names.dart' show Names;

const changed = '${Names.title}Changed';

@Component(
  selector: names.card,
  template: '<b>{{ title }} {{ size() }}</b>',
  exportAs: 'a' 'card',
  styles: [...names.styles, 'i { color: blue }'],
  hostDirectives: names.composed,
)
class Card {
  @Input(Names.title)
  String title = '';
  final size = input(1, alias: 'card' + 'Size');
  @Output(changed)
  final renamed = EventEmitter<String>();
  @HostBinding('attr.${names.prefix}')
  String get attribute => title;
  @HostListener(names.click)
  void clicked() => renamed.emit('clicked');
}

@Component(selector: Names.item, template: 'item', hostDirectives: [...names.composed])
class Item {}

@Pipe(names.prefix)
class FxPipe {
  String transform(Object? value) => '<$value>';
}

@Component(
  selector: 'app-root',
  template: r'<fx-card #c="acard" cardTitle="x" [cardSize]="2" (cardTitleChanged)="last = $event"/><fx-item/>{{ c.title | fx }}',
  imports: [Card, Item, FxPipe],
)
class App {
  String? last;
}
''',
      'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/app.ngx.dart';

void main() {
  final fixture = TestBed.createComponent(AppNgDef)..detectChanges();
  final card = querySelector(fixture.nativeElement, 'fx-card')!;
  dispatchEvent(card, 'click');
  print([attributeOf(card, 'fx'), attributeOf(card, 'data-marked'), fixture.componentInstance.last].join(' '));
  print(textContentOf(fixture.nativeElement));
  print([CardNgDef.styles.length, attributeOf(querySelector(fixture.nativeElement, 'fx-item')!, 'data-marked')]);
}
''',
    });
    addTearDown(() => dir.deleteSync(recursive: true));
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
    expect(stats.diagnostics, isEmpty);
    final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect((result.stdout as String).trim().split(RegExp('\r?\n')), ['x yes clicked', 'x 2item<x>', '[2, yes]']);
  });

  test('the entries of a constant list are checked', () {
    final stats = build({
      'lib/list.dart': '''
import 'package:ngx_next/core.dart';

@Component(selector: 'listed-cmp', template: '')
class Listed {}

const list = [Listed];
''',
      'lib/a.dart': '''
import 'package:ngx_next/core.dart';
import 'list.dart';

@Directive(selector: '[a]', hostDirectives: list)
class A {}
''',
    });
    expect([for (final d in stats.diagnostics) d.message], ['Host directive Listed cannot be a component']);
    expect(stats.diagnostics.single.toString(), contains('a.dart:4:45'));
  });

  test('other expressions are reported', () {
    final stats = build({
      'lib/a.dart': '''
import 'package:ngx_next/core.dart';

const loop = loop;
String name() => 'x';

@Directive(selector: loop, exportAs: missing)
class A {
  @Input(1 > 0 ? 'a' : 'b')
  int a = 0;
  @HostBinding(missing)
  int b = 0;
  final c = input(1, alias: name());
}

@Pipe(missing)
class P {
  int transform(Object? value) => 0;
}
''',
    });
    expect([for (final d in stats.diagnostics) '${d.code} ${d.message}'], unorderedEquals([
      'NG1010 selector must be a string',
      'NG1010 exportAs must be a string',
      "NG1010 @Input's alias must be a string",
      "NG1010 @HostBinding's argument must be a string",
      'NG1010 alias must be a string',
      'NG1010 @Pipe.name must be a string',
    ]));
  });
}
