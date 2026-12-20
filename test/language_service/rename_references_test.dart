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

  group('in the class hierarchy and the rest of the program', () {
    late Fixture h;
    setUp(() {
      h = Fixture({
        'lib/base.dart': r"""
import 'package:ngx_next/core.dart';

abstract class Titled {
  String get title;
}

mixin Loud implements Titled {
  String get loud => title.toUpperCase();
}

class Base implements Titled, OnInit {
  String title = 'base';
  static int count = 0;
  int _secret = 0;
  int get secret => _secret;
  @override
  void ngOnInit() => count++;
}
""",
        'lib/cmp.dart': r"""
import 'package:ngx_next/core.dart';

import 'base.dart';

@Component(selector: 'a-cmp', template: '{{ title }}{{ loud }}{{ _secret }}')
class ACmp extends Base with Loud {
  String get both => '$title ${this.title}';
  int _secret = 1;
}

@Component(selector: 'b-cmp', template: '<a-cmp #a></a-cmp>{{ a.title }}{{ title }}', imports: [ACmp])
class BCmp {
  String title = 'b';
  String of(ACmp a) => a.title;
}
""",
        'lib/scope.dart': r"""
import 'base.dart';

const title = 'top level';

class Scoped extends Base {
  String get x => title + this.title;
}
""",
        'test/cmp_test.dart': r"""
import 'package:fixture/cmp.dart';
import 'package:fixture/base.dart' as base;

void main() {
  final a = ACmp();
  // a.title is not code.
  print(a.title);
  print('${a?.title}');
  print(base.Base);
}
""",
        'lib/count.dart': r"""
import 'base.dart';

int get count => Base.count + Other.count;

class Other {
  static int count = 0;
}
""",
        'lib/unrelated.dart': 'String f(dynamic x) => x.title;\n',
      });
    });
    tearDown(() => h.dispose());

    Map<String, String> renamed(String rel, String needle, {int delta = 1}) {
      final edits = h.service.rename(h.path(rel), h.at(rel, needle, delta: delta), 'zz');
      return {
        for (final r in h.texts.keys)
          if (edits.where((e) => e.path == h.path(r)).toList() case final own when own.isNotEmpty)
            r: applyEdits(h.texts[r]!, own),
      };
    }

    test('overrides and inherited usages follow the member', () {
      final out = renamed('lib/cmp.dart', 'title }}{{ loud');
      expect(out.keys, unorderedEquals(['lib/base.dart', 'lib/cmp.dart', 'lib/scope.dart']));
      expect(out['lib/base.dart'], stringContainsInOrder(['String get zz;', 'loud => zz.', "String zz = 'base'"]));
      expect(out['lib/cmp.dart'], contains('{{ zz }}{{ loud }}'));
      expect(out['lib/cmp.dart'], contains(r"'$zz ${this.zz}'"));
      // Another class's member of that name.
      expect(out['lib/cmp.dart'], contains('{{ a.zz }}{{ title }}'));
      expect(out['lib/cmp.dart'], contains("String title = 'b';"));
      // The top-level variable comes before the inherited member.
      expect(out['lib/scope.dart'], contains('=> title + this.zz;'));
    });

    test('the usages it cannot resolve are told apart', () {
      final pos = h.at('lib/cmp.dart', 'title }}{{ loud', delta: 1);
      final possible = h.service.possibleUsages(h.path('lib/cmp.dart'), pos)!;
      expect(possible.name, 'title');
      expect([for (final l in possible.declarations) h.relative(l.path)],
          unorderedEquals(['lib/base.dart', 'lib/base.dart']));
      final others = possible.usages;
      expect([for (final l in others) '${h.relative(l.path)}:${l.range.start.line + 1}'],
          unorderedEquals(['lib/cmp.dart:14', 'test/cmp_test.dart:7', 'test/cmp_test.dart:8']));
      expect([for (final l in others) h.textAt(h.relative(l.path), l.range)], everyElement('title'));
    });

    test('private members of other libraries are others', () {
      final out = renamed('lib/cmp.dart', '_secret }}');
      expect(out.keys, ['lib/cmp.dart']);
    });

    test('static members follow their class', () {
      final out = renamed('lib/base.dart', 'count = 0');
      expect(out.keys, unorderedEquals(['lib/base.dart', 'lib/count.dart']));
      expect(out['lib/count.dart'], contains('int get count => Base.zz + Other.count;'));
    });

    test('the members of framework interfaces cannot be renamed', () {
      expect(h.service.prepareRename(h.path('lib/base.dart'), h.at('lib/base.dart', 'ngOnInit', delta: 1)), isNull);
    });
  });
}
