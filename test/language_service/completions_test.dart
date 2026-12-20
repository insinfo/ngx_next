import 'package:ngx_next/src/language_service/api.dart';
import 'package:test/test.dart';

import 'fixture_files.dart';
import 'support.dart';

void main() {
  late Fixture f;
  late String app;

  setUp(() {
    f = Fixture({
      'lib/widgets.dart': widgetsDart,
      'lib/other.dart': otherDart,
      'lib/app.dart': r"""
import 'package:ngx_next/core.dart';

import 'widgets.dart';

class Hero {
  Hero(this.name, this.id);
  final String name;
  final int id;
  String greet(String other) => 'hi $other';
}

@Component(
  selector: 'app-root',
  imports: [Counter, Highlight, ShoutPipe, Unless],
  template: '''<div></div>''',
)
class App {
  String title = 'Hello';
  final heroes = <Hero>[];
  Hero? selected;
  final count = signal(0);
  String _secret = '';
  void save(int id) {}
}
""",
    });
    app = f.path('lib/app.dart');
  });

  tearDown(() => f.dispose());

  /// Replaces the template with [template] (containing the cursor) and
  /// returns the completions at the cursor.
  List<LsCompletionItem> complete(String template) {
    final src = f.texts['lib/app.dart']!.replaceFirst(RegExp(r"template: '''[\s\S]*?'''"), "template: '''$template'''");
    f.edit('lib/app.dart', src);
    return f.service.getCompletions(app, f.pos('lib/app.dart'));
  }

  List<String> labels(List<LsCompletionItem> items) => [for (final i in items) i.label];

  test('component members and template locals in interpolations', () {
    final items = complete('@for (hero of heroes; track hero) { {{ ¦ }} }');
    final l = labels(items);
    expect(l, containsAll(['title', 'heroes', 'selected', 'count', 'save', 'hero', r'$index']));
    expect(l, isNot(contains('_secret')), reason: 'private members are not accessible from generated code');
    final save = items.firstWhere((i) => i.label == 'save');
    expect(save.kind, 'method');
    expect(save.detail, '(method) App.save(int id): void');
    final hero = items.firstWhere((i) => i.label == 'hero');
    expect(hero.kind, 'variable');
    expect(hero.detail, contains('Hero'));
  });

  test('members of the receiver type', () {
    final items = complete('@for (hero of heroes; track hero) { {{ hero.n¦ }} }');
    expect(labels(items), containsAll(['name', 'id', 'greet', 'hashCode', 'toString']));
    final name = items.firstWhere((i) => i.label == 'name');
    expect(name.kind, 'property');
    expect(f.textAt('lib/app.dart', name.replacementRange!), 'n');
  });

  test('members of a template variable typed by the context guard', () {
    f.edit(
        'lib/app.dart',
        "import 'package:ngx_next/common.dart';\n${f.texts['lib/app.dart']!}"
            .replaceFirst('imports: [Counter,', 'imports: [NgForOf, Counter,'));
    final items = complete('<p *ngFor="let h of heroes; let i = index">{{ h.n¦ }}</p>');
    expect(labels(items), containsAll(['name', 'id', 'greet']));
    final variable = complete('<p *ngFor="let h of heroes; let i = index">{{ ¦ }}</p>').firstWhere((i) => i.label == 'h');
    expect(variable.detail, contains('Hero'));
  });

  test('nullable receivers complete with ?.', () {
    final items = complete('{{ selected.¦ }}');
    final name = items.firstWhere((i) => i.label == 'name');
    expect(name.insertText, '?.name');
    expect(f.textAt('lib/app.dart', name.replacementRange!), '.');
  });

  test('signal call results', () {
    final items = complete('{{ count().¦ }}');
    expect(labels(items), containsAll(['isEven', 'abs', 'toDouble']));
  });

  test('element tags: DOM, in scope and importable components', () {
    final items = complete('<¦');
    final l = labels(items);
    expect(l, containsAll(['div', 'span', 'x-counter', 'x-badge']));
    final counter = items.firstWhere((i) => i.label == 'x-counter');
    expect(counter.kind, 'directive');
    expect(counter.additionalEdits, isEmpty);
    final badge = items.firstWhere((i) => i.label == 'x-badge');
    expect(badge.additionalEdits, isNotEmpty, reason: 'out-of-scope components are auto-imported');
    final edited = applyEdits(f.texts['lib/app.dart']!, badge.additionalEdits);
    expect(edited, contains("imports: [Counter, Highlight, ShoutPipe, Unless, Badge]"));
    expect(edited, contains("import 'other.dart';"));
  });

  test('attributes: inputs, outputs, two-way, DOM properties and events', () {
    final items = complete('<x-counter ¦></x-counter>');
    final l = labels(items);
    expect(l, containsAll(['[label]', 'label', '[(count)]', '(changed)', '(countChange)', '[note]', '[title]']));
    expect(l, contains('highlight'), reason: 'attribute selecting an in-scope directive');
    final input = items.firstWhere((i) => i.label == '[label]');
    expect(input.insertText, r'[label]="$1"');
    expect(input.insertTextIsSnippet, isTrue);
  });

  test('DOM events', () {
    final items = complete('<button ¦></button>');
    expect(labels(items), containsAll(['(click)', '(keydown)', '[disabled]']));
  });

  test('structural directive attributes', () {
    final items = complete('<div ¦></div>');
    expect(labels(items), contains('*xUnless'));
  });

  test('pipes in scope', () {
    final items = complete('{{ title | sh¦ }}');
    expect(labels(items), ['shout']);
    expect(items.single.kind, 'pipe');
  });

  test('blocks', () {
    final items = complete('@¦');
    final l = labels(items);
    expect(l, containsAll(['if', 'for', 'switch', 'defer', 'else', 'empty', 'placeholder', 'loading']));
    final forItem = items.firstWhere((i) => i.label == 'for');
    expect(forItem.insertText, r'for (${1:item} of ${2:items}; track ${3:\$index}) {$4}');
    expect(forItem.kind, 'block');
  });

  test('block parameters: @for track/let and context variables', () {
    expect(labels(complete('@for (hero of heroes; ¦) {}')), containsAll(['track', 'let']));
    expect(labels(complete(r'@for (hero of heroes; track hero; let i = ¦) {}')),
        containsAll([r'$index', r'$first', r'$last', r'$even', r'$odd', r'$count']));
  });

  test('block parameters: @defer triggers', () {
    expect(labels(complete('@defer (¦) {}')), containsAll(['on', 'when', 'prefetch on', 'hydrate never']));
    expect(labels(complete('@defer (on ¦) {}')), containsAll(['idle', 'viewport', 'interaction', 'hover', 'immediate', 'timer']));
  });

  test('event handlers offer \$event', () {
    final items = complete('<button (click)="¦"></button>');
    final ev = items.firstWhere((i) => i.label == r'$event');
    expect(ev.detail, contains('DomEvent'));
    expect(labels(items), contains('save'));
  });

  test('template references', () {
    final items = complete('<x-counter #c label="a"></x-counter>{{ c.¦ }}');
    expect(labels(items), containsAll(['label', 'count', 'inc']));
  });

  group('animations', () {
    setUp(() {
      f.write('lib/triggers.dart', """
import 'package:ngx_next/animations.dart';

const slideName = 'slide';
const slide = trigger(slideName, []);
const shared = [slide, trigger('grow', [])];
""");
      f.write('lib/base.dart', """
import 'package:ngx_next/animations.dart' as anim;
import 'package:ngx_next/core.dart';

@Component(selector: 'x-base', template: '', animations: [anim.trigger('inherited', [])])
class Base {}
""");
      f.edit('lib/app.dart', """
import 'package:ngx_next/animations.dart';
import 'package:ngx_next/core.dart';

import 'base.dart';
import 'triggers.dart';

@Component(
  selector: 'app-root',
  template: '''<div></div>''',
  animations: [trigger('fade', []), ...shared],
)
class App extends Base {}
""");
    });

    /// The text that the completions of [template] replace.
    String replaced(String template) {
      final ranges = {for (final i in complete(template)) i.replacementRange!.toString(): i.replacementRange!};
      final range = ranges.values.single;
      final lines = f.texts['lib/app.dart']!.split('\n');
      expect(range.start.line, range.end.line);
      return lines[range.start.line].substring(range.start.character, range.end.character);
    }

    const names = ['fade', 'slide', 'grow', 'inherited'];

    test('the triggers in a property binding', () {
      expect(labels(complete('<input [@my¦]>')), unorderedEquals([...names, '.disabled']));
      expect(replaced('<input [@my¦]>'), 'my');
      expect(labels(complete('<input [@¦]>')), unorderedEquals([...names, '.disabled']));
      expect(replaced('<input [@.dis¦]>'), '.dis');
    });

    test('the triggers in an event binding', () {
      expect(labels(complete('<input (@my¦)>')), unorderedEquals(names));
      expect(replaced('<input (@my¦)>'), 'my');
      expect(replaced('<input (@my¦.done)="x">'), 'my');
      expect(labels(complete('<input (@¦)>')), unorderedEquals(names));
    });

    test('the phases of a trigger', () {
      expect(labels(complete('<input (@my.do¦)>')), ['start', 'done']);
      expect(replaced('<input (@my.do¦)>'), 'do');
      expect(labels(complete('<input (@my.¦)>')), ['start', 'done']);
    });
  });
}
