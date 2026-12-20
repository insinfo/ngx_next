import 'package:ngx_next/src/cli/paths.dart';
import 'package:ngx_next/src/language_service/api.dart';
import 'package:test/test.dart';

import 'fixture_files.dart';
import 'support.dart';

void main() {
  late Fixture f;
  late String app;
  late String guarded;
  const rel = 'lib/app.dart';

  setUpAll(() {
    f = Fixture({
      'lib/widgets.dart': widgetsDart,
      'lib/ext.html': '<p>{{ title }}</p>\n<x-counter label="x"></x-counter>\n',
      'lib/ext.dart': r"""
import 'package:ngx_next/core.dart';

import 'widgets.dart';

@Component(selector: 'ext-cmp', templateUrl: 'ext.html', imports: [Counter])
class Ext {
  String title = '';
}
""",
      'lib/app.dart': r"""
import 'package:ngx_next/core.dart';

import 'widgets.dart';

class Hero {
  Hero(this.name);
  final String name;
}

@Component(
  selector: 'app-root',
  imports: [Counter, ShoutPipe],
  template: '''
<h1>{{ title | shout }}</h1>
@for (hero of heroes; track hero) {<p>{{ hero.name }}</p>}
<x-counter #ctr label="a" (changed)="save()"></x-counter>{{ ctr.label() }}
@let n = heroes.length; {{ n }}
''',
)
class App {
  String title = 'Hello';
  final heroes = <Hero>[];
  void save() {}
}
""",
      'lib/guarded.dart': r"""
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

@Component(
  selector: 'guarded-cmp',
  imports: [NgForOf],
  template: '''
<p *ngFor="let hero of heroes; let i = index">{{ i }}{{ hero }}</p>
<ng-template ngFor [ngForOf]="heroes" let-n="index">{{ n }}</ng-template>
<ng-template let-free>{{ free }}</ng-template>
''',
)
class Guarded {
  final heroes = <String>[];
}
""",
    });
    app = f.path(rel);
    guarded = f.path('lib/guarded.dart');
  });

  tearDownAll(() => f.dispose());

  List<LsLocation> defs(String needle, {int delta = 1, int occurrence = 0}) =>
      f.service.getDefinition(app, f.at(rel, needle, delta: delta, occurrence: occurrence));

  String textOf(LsLocation l) {
    final rel = f.relative(l.path);
    return f.textAt(rel, l.range);
  }

  test('component member', () {
    final d = defs('title |');
    expect(d, hasLength(1));
    expect(d.single.path, app);
    expect(textOf(d.single), 'title');
    expect(d.single.range.start, f.at(rel, 'title = '));
  });

  test('template variable usage jumps to its declaration', () {
    final d = defs('hero.name');
    expect(d.single.path, app);
    expect(d.single.range.start, f.at(rel, 'hero of'));
  });

  test('template variable declarations jump to the property of the context', () {
    LsLocation at(String needle, {int delta = 1}) =>
        f.service.getDefinition(guarded, f.at('lib/guarded.dart', needle, delta: delta)).single;
    for (final (needle, delta) in [('i = index', 1), ('let-n="index"', 5), ('let-n="index"', 8)]) {
      final d = at(needle, delta: delta);
      expect(toPosixPath(d.path), endsWith('lib/src/common/directives/ng_for_of.dart'), reason: needle);
      expect(d.range.start, isNot(const LsPosition(0, 0)));
    }
    final index = at('i = index'), implicit = at('let hero of', delta: 5);
    expect(implicit.path, index.path);
    expect(implicit.range.start.line, lessThan(index.range.start.line));
    // A template without a typed context.
    expect(f.service.getDefinition(guarded, f.at('lib/guarded.dart', 'let-free', delta: 5)), isEmpty);
  });

  test('@let usage', () {
    final d = defs('{{ n }}', delta: 3);
    expect(d.single.range.start, f.at(rel, 'n = heroes'));
  });

  test('reference usage', () {
    final d = defs('ctr.label', delta: 0);
    expect(d.single.range.start, f.at(rel, 'ctr label'));
  });

  test('component tag, input, output and pipe go to Dart declarations', () {
    final widgets = f.path('lib/widgets.dart');
    final tag = defs('x-counter #');
    expect(tag.single.path, widgets);
    expect(textOf(tag.single), 'Counter');
    final input = defs('label="a"');
    expect(input.single.path, widgets);
    expect(textOf(input.single), 'label');
    final output = defs('changed');
    expect(textOf(output.single), 'changed');
    final pipe = defs('shout');
    expect(textOf(pipe.single), 'transform');
  });

  test('member of a template variable type', () {
    final d = defs('name }}');
    expect(textOf(d.single), 'name');
    expect(d.single.range.start, f.at(rel, 'name;'));
  });

  test('type definitions', () {
    final t = f.service.getTypeDefinition(app, f.at(rel, 'hero.name', delta: 1));
    expect(textOf(t.single), 'Hero');
  });

  test('external templates', () {
    final html = f.path('lib/ext.html');
    final d = f.service.getDefinition(html, f.at('lib/ext.html', 'title', delta: 1));
    expect(d.single.path, f.path('lib/ext.dart'));
    expect(textOf(d.single), 'title');
  });

  test('templateUrl string jumps to the template file', () {
    final d = f.service.getDefinition(f.path('lib/ext.dart'), f.at('lib/ext.dart', 'ext.html', delta: 2));
    expect(d.single.path, f.path('lib/ext.html'));
  });

  test('component <-> template navigation', () {
    final comps = f.service.getComponentLocationsForTemplate(f.path('lib/ext.html'));
    expect(textOf(comps.single), 'Ext');
    final tpl = f.service.getTemplateLocationForComponent(f.path('lib/ext.dart'), f.at('lib/ext.dart', 'class Ext', delta: 7));
    expect(tpl!.path, f.path('lib/ext.html'));
    final inline = f.service.getTemplateLocationForComponent(app, f.at(rel, 'class App', delta: 7));
    expect(inline!.path, app);
    expect(textOf(inline), startsWith("'''"));
  });
}
