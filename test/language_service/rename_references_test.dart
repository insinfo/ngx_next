import 'package:ngx_next/src/language_service/api.dart';
import 'package:test/test.dart';

import 'fixture_files.dart';
import 'support.dart';

void main() {
  late Fixture f;
  const rel = 'lib/app.dart';
  const extRel = 'lib/ext.dart';
  const htmlRel = 'lib/ext.html';

  setUp(() {
    f = Fixture({
      'lib/widgets.dart': widgetsDart,
      htmlRel: '<x-counter [label]="name" (changed)="name = \'x\'"></x-counter>{{ name | shout }}\n',
      extRel: r"""
import 'package:ngx_next/core.dart';

import 'widgets.dart';

@Component(selector: 'ext-cmp', templateUrl: 'ext.html', imports: [Counter, ShoutPipe])
class Ext {
  String name = '';
}
""",
      rel: r"""
import 'package:ngx_next/core.dart';

import 'widgets.dart';

@Component(
  selector: 'app-root',
  imports: [Counter, ShoutPipe],
  template: '''
<x-counter #ctr label="a" [note]="title"></x-counter>
<h1 [title]="title">{{ title | shout }} {{ ctr.note }}</h1>
@for (item of items; track item) {<i>{{ item }}{{ item.length }}</i>}
''',
)
class App {
  String title = 'Hello';
  final items = <String>[];

  void reset() {
    title = '';
    this.title = 'x';
  }

  void shadow(String title) {
    print(title);
  }
}
""",
    });
  });

  tearDown(() => f.dispose());

  Map<String, List<String>> byFile(List<LsLocation> locs) {
    final out = <String, List<String>>{};
    for (final l in locs) {
      final r = f.relative(l.path);
      out.putIfAbsent(r, () => []).add(f.textAt(r, l.range));
    }
    return out;
  }

  test('references of a component member from the template', () {
    final refs = f.service.getReferences(f.path(rel), f.at(rel, 'title | shout', delta: 1));
    final files = byFile(refs);
    // Declaration, 3 template reads, `title =` and `this.title` in the class;
    // the parameter `title` of `shadow` is not the member.
    expect(files[rel], hasLength(6));
    expect(files[rel]!.toSet(), {'title'});
  });

  test('references from the Dart declaration include template usages', () {
    final refs = f.service.getReferences(f.path(rel), f.at(rel, 'title = ', delta: 1));
    expect(byFile(refs)[rel], hasLength(6));
  });

  test('references of an input across templates', () {
    final refs = f.service.getReferences(f.path(rel), f.at(rel, 'note]', delta: 1));
    final files = byFile(refs);
    expect(files['lib/widgets.dart'], ['note']);
    expect(files[rel], ['note', 'note'], reason: '[note] binding and ctr.note read');
  });

  test('references of a template variable', () {
    final refs = f.service.getReferences(f.path(rel), f.at(rel, 'item }}', delta: 1));
    expect(byFile(refs)[rel], ['item', 'item', 'item', 'item'], reason: 'declaration, track and two reads');
  });

  test('references of a pipe', () {
    final refs = f.service.getReferences(f.path(rel), f.at(rel, 'shout', delta: 1));
    final files = byFile(refs);
    expect(files['lib/widgets.dart'], ['shout']);
    expect(files[rel], ['shout']);
    expect(files[htmlRel], ['shout']);
  });

  test('rename a component member everywhere it is used', () {
    final pos = f.at(rel, 'title | shout', delta: 1);
    final prep = f.service.prepareRename(f.path(rel), pos);
    expect(prep!.placeholder, 'title');
    final edits = f.service.rename(f.path(rel), pos, 'heading');
    final out = applyEdits(f.texts[rel]!, edits.where((e) => e.path == f.path(rel)).toList());
    expect(out, contains('[note]="heading"'));
    expect(out, contains('[title]="heading">{{ heading | shout }}'));
    expect(out, contains("String heading = 'Hello';"));
    expect(out, contains("heading = '';"));
    expect(out, contains("this.heading = 'x';"));
    expect(out, contains('void shadow(String title) {\n    print(title);'));
  });

  test('rename a component member in strings, and next to what shadows it', () {
    f.edit(extRel, r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'ext-cmp', template: '{{ name }}')
class Ext {
  Ext(String name) : name = name;
  String name;
  String get hello => 'Hello, $name! ${name.length}';
  void f() {
    if (name == '') {
      final name = 'x';
      print(name);
    }
    name = [for (final name in ['a']) name].join(name);
  }
}
""");
    String renamed(String to) => applyEdits(f.texts[extRel]!, f.service.rename(f.path(extRel), f.at(extRel, 'name }}'), to));
    final out = renamed('title');
    expect(out, contains('{{ title }}'));
    expect(out, contains('Ext(String name) : title = name;'));
    expect(out, contains(r"'Hello, $title! ${title.length}'"));
    expect(out, contains("if (title == '') {\n      final name = 'x';\n      print(name);"));
    expect(out, contains("title = [for (final name in ['a']) name].join(title);"));
    expect(renamed(r'a$b'), contains(r"'Hello, ${a$b}! ${a$b.length}'"));
  });

  test('rename an input renames bindings in all templates', () {
    final edits = f.service.rename(f.path(rel), f.at(rel, 'label="a"', delta: 1), 'caption');
    final widgets = applyEdits(f.texts['lib/widgets.dart']!, edits.where((e) => e.path == f.path('lib/widgets.dart')).toList());
    expect(widgets, contains('final caption = input.required<String>();'));
    final app = applyEdits(f.texts[rel]!, edits.where((e) => e.path == f.path(rel)).toList());
    expect(app, contains('<x-counter #ctr caption="a"'));
    final html = applyEdits(f.texts[htmlRel]!, edits.where((e) => e.path == f.path(htmlRel)).toList());
    expect(html, contains('[caption]="name"'));
  });

  test('rename a template variable', () {
    final edits = f.service.rename(f.path(rel), f.at(rel, 'item of', delta: 1), 'it');
    final out = applyEdits(f.texts[rel]!, edits);
    expect(out, contains('@for (it of items; track it) {<i>{{ it }}{{ it.length }}</i>}'));
  });

  test('rename a reference of @defer triggers', () {
    f.write(htmlRel, """
<b #near>{{ near.title }}</b><i #nearby></i>
@defer (on viewport(near); prefetch on hover(near)) { <p #other></p> }
@defer (on viewport({rootMargin: '9px', trigger: near}), interaction(nearby)) { a }
@defer (on interaction( inner )) { b } @placeholder { <u #inner></u> }
""");
    String renamed(LsPosition at) => applyEdits(f.texts[htmlRel]!, f.service.rename(f.path(htmlRel), at, 'close'));
    const expected = """
<b #close>{{ close.title }}</b><i #nearby></i>
@defer (on viewport(close); prefetch on hover(close)) { <p #other></p> }
@defer (on viewport({rootMargin: '9px', trigger: close}), interaction(nearby)) { a }
@defer (on interaction( inner )) { b } @placeholder { <u #inner></u> }
""";
    expect(renamed(f.at(htmlRel, 'near>', delta: 1)), expected);
    expect(renamed(f.at(htmlRel, 'viewport(near', delta: 10)), expected);
    expect(renamed(f.at(htmlRel, 'trigger: near', delta: 10)), expected);
    expect(renamed(f.at(htmlRel, 'inner )', delta: 1)), allOf(contains('interaction( close )'), contains('<u #close>')));
  });

  test('rename a pipe renames the @Pipe name and its applications', () {
    final edits = f.service.rename(f.path(rel), f.at(rel, 'shout', delta: 1), 'yell');
    expect(applyEdits(f.texts['lib/widgets.dart']!, edits.where((e) => e.path == f.path('lib/widgets.dart')).toList()),
        contains("@Pipe('yell')"));
    expect(applyEdits(f.texts[htmlRel]!, edits.where((e) => e.path == f.path(htmlRel)).toList()),
        contains('{{ name | yell }}'));
  });

  test('rename in external templates and assignments', () {
    final html = f.path(htmlRel);
    final edits = f.service.rename(html, f.at(htmlRel, 'name"', delta: 1), 'label2');
    final out = applyEdits(f.texts[htmlRel]!, edits.where((e) => e.path == html).toList());
    expect(out, '<x-counter [label]="label2" (changed)="label2 = \'x\'"></x-counter>{{ label2 | shout }}\n');
    expect(applyEdits(f.texts[extRel]!, edits.where((e) => e.path == f.path(extRel)).toList()), contains("String label2 = '';"));
  });

  test('invalid names and SDK members cannot be renamed', () {
    expect(f.service.rename(f.path(rel), f.at(rel, 'title | shout', delta: 1), 'not valid'), isEmpty);
    expect(f.service.prepareRename(f.path(rel), f.at(rel, 'length', delta: 1)), isNull);
  });
}
