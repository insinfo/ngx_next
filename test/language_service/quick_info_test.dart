import 'package:ngx_next/src/language_service/api.dart';
import 'package:test/test.dart';

import 'fixture_files.dart';
import 'support.dart';

void main() {
  late Fixture f;
  late String app;
  const rel = 'lib/app.dart';

  setUpAll(() {
    f = Fixture({
      'lib/widgets.dart': widgetsDart,
      'lib/app.dart': r"""
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

import 'widgets.dart';

class Hero {
  Hero(this.name);
  /// The hero's name.
  final String name;
}

@Component(
  selector: 'app-root',
  imports: [Counter, Highlight, ShoutPipe, NgForOf, NgIf],
  template: '''
<h1 [title]="title">{{ title | shout }}</h1>
@for (hero of heroes; track hero; let i = \$index) {<p>{{ i }} {{ hero.name }}</p>}
@if (selected; as sel) {<b>{{ sel.name }}</b>}
@let upper = title.toUpperCase();
<x-counter #ctr label="a" [(count)]="clicks" (changed)="save(\$event)"></x-counter>
<input #box (keyup)="save(1)">
<span highlight>{{ \$any(title).foo }}</span>
@defer (on idle) {<i>x</i>} @placeholder {<i>p</i>}
@boundary {<i>b</i>} @error (let err, retry = \$reset) {<u (click)="retry()">{{ err }} {{ \$error }}</u>}
<ul><li *ngFor="let h of heroes; let n = index">{{ h.name }}{{ n }}</li></ul>
<ng-template [ngIf]="selected" let-s>{{ s.name }}</ng-template>
<ng-template let-free>{{ free }}</ng-template>
''',
)
class App {
  /// The page title.
  String title = 'Hello';
  final heroes = <Hero>[];
  Hero? selected;
  final clicks = signal(1);

  /// Saves.
  void save(int id) {}
}
""",
    });
    app = f.path(rel);
  });

  tearDownAll(() => f.dispose());

  LsHover hover(String needle, {int delta = 1, int occurrence = 0}) {
    final h = f.service.getQuickInfo(app, f.at(rel, needle, delta: delta, occurrence: occurrence));
    expect(h, isNotNull, reason: 'no hover at $needle');
    return h!;
  }

  test('component property with docs', () {
    final h = hover('title', occurrence: 1);
    expect(h.markdown, contains('(property) App.title: String'));
    expect(h.markdown, contains('The page title.'));
    expect(f.textAt(rel, h.range), 'title');
  });

  test('method', () {
    expect(hover('save(\\\$event').markdown, contains('(method) App.save(int id): void'));
  });

  test('@for variables', () {
    expect(hover('hero.name').markdown, contains('(variable) hero: Hero'));
    expect(hover('{{ i }}', delta: 3).markdown, contains('(variable) i: int'));
    expect(hover('name }}').markdown, contains('(property) Hero.name: String'));
  });

  test('@if alias is non-nullable', () {
    expect(hover('sel.name').markdown, contains('(variable) sel: Hero'));
    expect(hover('sel.name').markdown, isNot(contains('Hero?')));
  });

  test('@error context variables', () {
    expect(hover('{{ err }}', delta: 3).markdown, contains('(variable) err: Object'));
    expect(hover('retry()').markdown, contains('(variable) retry: void Function()'));
    expect(hover('error }}').markdown, contains(r'$error: Object'));
  });

  test('template variables are typed by the context guard', () {
    // `NgForOf<Hero, List<Hero>>` is inferred from `ngForOf`, and its
    // `ngTemplateContextGuard` types the context (`NgForOfContext`).
    expect(hover('h.name', delta: 0).markdown, contains('(variable) h: Hero'));
    expect(hover('n }}', delta: 0).markdown, contains('(variable) n: int'));
    // `NgIfContext.\$implicit` is `NonNullInTemplate<T>?`.
    expect(hover('{{ s.name', delta: 3).markdown, contains('(variable) s: Hero'));
    expect(hover('{{ s.name', delta: 3).markdown, isNot(contains('Hero?')));
    // No guarding directive: Angular types the context `any`.
    expect(hover('free }}', delta: 0).markdown, contains('(variable) free: dynamic'));
  });

  test('@let', () {
    expect(hover('upper').markdown, contains('(let) upper: String'));
  });

  test('pipes', () {
    expect(hover('shout').markdown, contains('(pipe) ShoutPipe.transform(String value, [String suffix]): String'));
  });

  test('components and inputs/outputs', () {
    final tag = hover('x-counter');
    expect(tag.markdown, contains('(component) Counter'));
    expect(tag.markdown, contains('A counter component.'));
    expect(hover('label=').markdown, contains('(property) Counter.label: InputSignal<String>'));
    expect(hover('changed').markdown, contains('(event) Counter.changed: OutputEmitterRef<int>'));
    expect(hover('count)]').markdown, contains('Counter.count'));
  });

  test('references', () {
    expect(hover('#ctr', delta: 2).markdown, contains('(reference) ctr: Counter'));
    expect(hover('#box', delta: 2).markdown, contains('(reference) box: ElementHandle'));
  });

  test('\$event', () {
    expect(hover(r'\$event', delta: 3).markdown, contains(r'(parameter) $event: int'));
  });

  test('attribute directives and DOM elements', () {
    expect(hover('highlight>').markdown, contains('(property) Highlight.on: InputSignal<bool>'));
    expect(hover('<h1', delta: 2).markdown, contains('(element) h1'));
  });

  test('\$any', () {
    expect(hover(r'\$any', delta: 2).markdown, contains(r'(method) $any'));
  });

  test('built-in blocks and triggers', () {
    final defer = hover('@defer');
    expect(defer.markdown, contains('(block) @defer'));
    expect(defer.markdown, contains('https://angular.dev/guide/templates/defer#defer'));
    expect(f.textAt(rel, defer.range), '@defer');
    expect(hover('idle').markdown, contains('(trigger) idle'));
    expect(hover('track').markdown, contains('(keyword) track'));
    expect(hover('@placeholder').markdown, contains('(block) @placeholder'));
  });

  test('types generic directives by the directiveTypes of AngularDart', () {
    final f = Fixture({
      'lib/app.dart': """
import 'package:ngx_next/compat/ngdart/angular.dart';

@Component(selector: 'generic', template: '')
class Generic<T> {
  late T item;
}

@Component(
  selector: 'app-root',
  template: '<generic #a></generic><generic #b></generic>{{ a.item }}{{ b.item }}',
  directives: [Generic],
  directiveTypes: [Typed<Generic<String>>(), Typed<Generic>.of([int], on: 'b')],
)
class App {}
""",
    });
    addTearDown(f.dispose);
    final app = f.path('lib/app.dart');
    String hover(String needle) => f.service.getQuickInfo(app, f.at(rel, needle, delta: 2))!.markdown;

    expect(hover('a.item'), contains('Generic.item: String'));
    expect(hover('b.item'), contains('Generic.item: int'));
  });
}
