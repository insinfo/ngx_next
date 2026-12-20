// End-to-end: typed templates (Angular's type-check block semantics as they
// shape generated code). Generic directives and components get their type
// arguments inferred from the expressions bound to their inputs (Angular's
// type constructors), template variables are typed by the structural
// directive's `ngTemplateContextGuard`, and `ngTemplateGuard_<input>` / `@if`
// narrow the expressions of the template. The generated code must compile
// (`dart analyze`, `dart run`) with typed callbacks such as a
// `(int, Task)` trackBy, and type mismatches must be reported by Dart in the
// generated code, as strictTemplates reports them in the type-check block.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

const _pubspec = 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n';

const _app = r"""
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

class Task {
  Task(this.id, this.title, [this.subtasks = const []]);
  final int id;
  final String title;
  final List<Task> subtasks;
}

class RepeatContext<T> {
  RepeatContext(this.$implicit, this.index);
  final T $implicit;
  final int index;
}

/// A generic structural directive: a signal input typed by its type
/// parameter and a template context guard.
@Directive(selector: '[repeat]')
class Repeat<T> implements DoCheck {
  Repeat()
      : _vc = inject<ViewContainerRef>(ViewContainerRef),
        _tpl = inject<TemplateRef<Object?>>(TemplateRef);

  final ViewContainerRef _vc;
  final TemplateRef<Object?> _tpl;
  final items = input.required<List<T>>(alias: 'repeat');
  List<T>? _rendered;

  static RepeatContext<T> ngTemplateContextGuard<T>(Repeat<T> dir, Object? ctx) => ctx as RepeatContext<T>;

  @override
  void ngDoCheck() {
    final items = this.items();
    if (identical(items, _rendered)) return;
    if (_rendered == null) print('created $runtimeType');
    _rendered = items;
    _vc.clear();
    for (var i = 0; i < items.length; i++) {
      _vc.createEmbeddedView<Object?>(_tpl, RepeatContext<T>(items[i], i));
    }
  }
}

/// A structural directive narrowing the expression bound to its input with
/// a guard function (Angular's `ngTemplateGuard_<input>` invocation guard).
@Directive(selector: '[ifTask]')
class IfTask implements DoCheck {
  IfTask()
      : _vc = inject<ViewContainerRef>(ViewContainerRef),
        _tpl = inject<TemplateRef<Object?>>(TemplateRef);

  final ViewContainerRef _vc;
  final TemplateRef<Object?> _tpl;
  final value = input<Object?>(null, alias: 'ifTask');
  bool _shown = false;

  static Task ngTemplateGuard_ifTask(IfTask dir, Object? value) => value as Task;

  @override
  void ngDoCheck() {
    if (!_shown && value() is Task) {
      _shown = true;
      _vc.createEmbeddedView<Object?>(_tpl, null);
    }
  }
}

/// A generic component: signal inputs and an output typed by `T`.
@Component(
  selector: 'pick-list',
  imports: [CommonModule],
  template: '<button *ngFor="let o of options()" (click)="pick(o)">{{ label()(o) }}</button>',
)
class PickList<T> {
  final options = input.required<List<T>>();
  final label = input<String Function(T)>((T o) => '$o');
  final picked = output<T>();

  String defaultLabel(T o) => 'item $o';

  void pick(T o) => picked.emit(o);
}

/// A generic component with a bounded type parameter: instantiated to its
/// bound when nothing constrains it.
@Component(selector: 'num-view', template: '{{ kind }}:{{ value()?.abs() }}')
class NumView<T extends num> {
  final value = input<T?>(null);
  String get kind => '$T';
}

@Component(
  selector: 'app-root',
  imports: [CommonModule, Repeat, IfTask, PickList, NumView],
  template: '''
    <ul>
      <li *ngFor="let t of tasks; let i = index; trackBy: byId">
        {{ i.isEven ? 'even' : 'odd' }} {{ t.title.toUpperCase() }}
        <i *ngFor="let s of t.subtasks; let j = index">[{{ j + 1 }}:{{ s.title.length }}]</i>
      </li>
    </ul>
    <p *ngIf="current as c">as: {{ c.title }} guard: {{ current.title }}</p>
    <p *ngIf="current; let c2">let: {{ c2.id + 1 }}</p>
    @if (current) {
      <span>if: {{ current.title }}</span>
    } @else if (other == null) {
      <span>none</span>
    } @else {
      <span>else: {{ other.title }}</span>
    }
    @switch (current) {
      @case (null) { <span>switch: none</span> }
      @case (other) { <span>switch: other {{ current.title }}</span> }
      @default { <span>switch: {{ current.title }}</span> }
    }
    @switch (mode) {
      @default { <span>mode: {{ mode }}</span> }
      @case ('a') { <span>mode a: {{ mode.length }}</span> }
      @case ('bb')
      @case ('cc') { <span>mode b or c: {{ mode.length }}</span> }
    }
    <b *repeat="tasks; let item; let n = index">{{ n }}={{ item.id }}</b>
    <b *repeat="tasks; let t">{{ t.subtasks.length }}</b>
    <s *repeat="\$any(raw); let x">{{ x.whatever }}</s>
    <em *ifTask="anything">{{ anything.title }}</em>
    <pick-list [options]="tasks" [label]="taskLabel" (picked)="onPicked(\$event)"></pick-list>
    <pick-list #pl [options]="tasks" [label]="pl.defaultLabel"></pick-list>
    <ng-template #tpl let-v let-k="key"><u>{{ v }}{{ k }}</u></ng-template>
    <ng-container *ngTemplateOutlet="tpl; context: {\$implicit: 'map', key: 1}"></ng-container>
    <ng-container *ngFor="let w of (words | slice:0:1)">{{ w }}</ng-container>
    <num-view [value]="-2.5"></num-view><num-view></num-view><num-view [value]="\$any(seven)"></num-view>
    @let first = tasks[0];
    <var>{{ first.title.length }}</var>
  ''',
)
class AppComponent {
  List<Task> tasks = [
    Task(1, 'first', [Task(11, 'a'), Task(12, 'bb')]),
    Task(2, 'second'),
  ];
  Task? current = Task(3, 'current');
  Task? other;
  String? mode = 'cc';
  Object? anything = Task(4, 'anything');
  final raw = <Object?>[];
  final words = <String>['typed'];
  Object? seven = -7;
  String picked = '';

  Object? byId(int index, Task task) => task.id;

  String taskLabel(Task t) => 'label ${t.title}';

  void onPicked(Task t) => print('picked ${t.title}');
}
""";

const _main = r"""
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

class ClickRenderer extends ServerRenderer {
  ClickRenderer(super.document);

  final listeners = <(Object, String, void Function(DomEvent))>[];

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) {
    final entry = (target, eventName, callback);
    listeners.add(entry);
    return () => listeners.remove(entry);
  }
}

class _ClickEvent implements DomEvent {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<void> main() async {
  final doc = SDocument();
  doc.body.appendChild(SElement('app-root'));
  final renderer = ClickRenderer(doc);
  final app = await createApplicationRef(renderer: renderer, platformId: 'browser', document: doc);
  app.bootstrap(AppComponentNgDef);
  await app.whenStable();
  print('---');
  print(doc.body.outerHtml
      .replaceAll('<!---->', '')
      .replaceAll(RegExp(r' _ng(host|content)-[\w-]+=""'), '')
      .replaceAll(RegExp(r'\s+'), ' '));
  print('---');
  final clicks = [for (final l in renderer.listeners) if (l.$2 == 'click') l];
  clicks.first.$3(_ClickEvent());
  await app.whenStable();
}
""";

/// A component whose template has type errors strictTemplates reports.
const _bad = r"""
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

class Task {
  Task(this.id);
  final int id;
}

@Directive(selector: '[two]')
class Two {
  final two = model(0);
}

@Component(
  selector: 'bad-list',
  imports: [CommonModule, Two],
  template: '''
    <li *ngFor="let t of tasks; trackBy: byName">{{ t.id }}</li>
    <ng-template ngFor [ngForOf]="tasks" let-m="missing">{{ m }}</ng-template>
    <p>{{ current.id }}</p>
    <p *ngIf="current">{{ current.id }}</p>
    @for (n of numbers; track n) {<b [(two)]="n"></b>}
    @for (s of signals; track s) {<b [(two)]="s"></b>}
  ''',
)
class BadList {
  final numbers = [1];
  final signals = [signal(1)];
  List<Task> tasks = [];
  Task? current;

  Object? byName(int index, String name) => name;
}
""";

void main() {
  group('typed templates', () {
    late Directory dir;
    late String generated;
    late List<String> out;
    late String analysis;

    setUpAll(() async {
      dir = setUpPackage({'pubspec.yaml': _pubspec, 'lib/app.dart': _app, 'bin/main.dart': _main});
      final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
      expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
      generated = File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
      final analyze = await Process.run(Platform.resolvedExecutable, ['analyze', '--fatal-infos', 'lib'],
          workingDirectory: dir.path);
      analysis = '${analyze.stdout}${analyze.stderr}';
      // Not `dart run`, which may resolve the packages of the fixture again.
      final run = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
      if (run.exitCode != 0) fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}\n$generated');
      out = (run.stdout as String).replaceAll('\r\n', '\n').split('---\n');
    });

    tearDownAll(() {
      if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
    });

    test('the generated code has no analysis issues', () {
      expect(analysis, contains('No issues found!'), reason: '$analysis\n$generated');
    });

    test('generic directives are created with the inferred type arguments', () {
      // Type constructors (Angular's TcbDirectiveCtorOp): witnesses of the
      // bound expressions in a branch never taken.
      expect(generated, contains('_ngx2.NgForOfNgTypeCtor(ngForOf: false ? (ctx.tasks).ngxWitness : null'));
      // A method read by a binding is a tear-off cached in the view (`_toN`),
      // the same function on every check.
      final tearOff = RegExp(r'late final (_to\d+) = ctx\.byId;').firstMatch(generated)!.group(1)!;
      expect(generated, contains('ngForTrackBy: false ? ($tearOff).ngxWitness : null'));
      expect(out[0], contains('created Repeat<Task>'));
      // A `dynamic` expression constrains nothing: instantiated to bounds.
      expect(out[0], contains('created Repeat<dynamic>'));
    });

    test('template variables are read through the context guard, typed', () {
      expect(generated, isNot(contains('dynamic get v\$t ')));
      expect(generated, contains('NgForOf.ngTemplateContextGuard(declaration._d'));
      expect(generated, contains('NgIf.ngTemplateContextGuard(declaration._d'));
      // `[ngTemplateOutletContext]` maps keep the dynamic read.
      expect(generated, contains("ngx.contextRead(context, 'key'"));
      final html = out[1];
      expect(html, contains('even FIRST'));
      expect(html, contains('odd SECOND'));
      expect(html, contains('<i>[1:1]</i><i>[2:2]</i>'));
      expect(html, contains('<b>0=1</b><b>1=2</b>'));
      expect(html, contains('<b>2</b><b>0</b>'));
      expect(html, contains('<u>map1</u>'));
      expect(html, contains('typed'));
    });

    test('template guards and @if narrow the guarded expressions', () {
      final html = out[1];
      expect(html, contains('as: current guard: current'));
      expect(html, contains('let: 4'));
      expect(html, contains('<span>if: current</span>'));
      expect(html, contains('<em>anything</em>'));
      expect(generated, contains('ctx.current!.title'));
      expect(generated, contains('IfTask.ngTemplateGuard_ifTask(declaration._d'));
    });

    test('@switch narrows its expression in the cases', () {
      final html = out[1];
      expect(html, contains('<span>switch: current</span>'));
      expect(html, contains('<span>mode b or c: 2</span>'));
      // Only the null case excludes null from `@default`.
      expect(generated, contains('ngx.str(ctx.mode)'));
    });

    test('generic components: typed inputs and outputs, circular references', () {
      final html = out[1];
      expect(html, contains('<button>label first</button>'));
      expect(html, contains("<button>item Instance of 'Task'</button>"));
      expect(out[2], contains('picked first'));
      // The views of a generic component are generic over its type
      // parameters (Angular's type-check block): they read the instance
      // with the inferred type arguments.
      expect(generated, contains('final class _PickListView<T> extends ngx.ComponentView<PickListNgType>'));
      expect(generated, contains('_PickListTemplate0<T> extends ngx.TemplateView<_PickListView<T>, Object?>'));
      expect(generated, contains('factory: _tc'));
    });

    test('generic components fall back to the bounds of their type parameters', () {
      expect(out[1], contains('<num-view>double:2.5</num-view><num-view>num:</num-view><num-view>num:7</num-view>'));
    });

    test('@let declarations are typed by their expression', () {
      expect(out[1], contains('<var>5</var>'));
    });
  });

  group('type mismatches are reported in the generated code', () {
    late Directory dir;
    late String analysis;

    setUpAll(() async {
      dir = setUpPackage({'pubspec.yaml': _pubspec, 'lib/bad.dart': _bad});
      final stats = Builder(BuildOptions(root: dir, dirs: const ['lib'])).build();
      expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
      final analyze =
          await Process.run(Platform.resolvedExecutable, ['analyze', 'lib/bad.ngx.dart'], workingDirectory: dir.path);
      analysis = '${analyze.stdout}${analyze.stderr}';
    });

    tearDownAll(() {
      if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
    });

    test('an input whose type conflicts with the inferred type arguments', () {
      // strictTemplates: TS2322 on `ngForTrackBy` (TrackByFunction<Task>).
      expect(analysis, contains("Parameter 'ngForTrackBy'"));
    });

    test('a template variable missing from the guarded context', () {
      expect(analysis, matches("The (getter|member) 'missing' isn't defined for the type 'NgForOfContext<Task, List<Task>>'"));
    });

    test('a two-way binding to a template variable that is not a signal', () {
      // Angular's NG8005.
      final writes = RegExp("The argument type 'int' can't be assigned to the parameter type 'WritableSignal<")
          .allMatches(analysis);
      expect(writes, hasLength(2), reason: analysis); // the value and the write
    });

    test('a nullable read outside of a guard, but not inside', () {
      final nullable = RegExp("The property 'id' can't be unconditionally accessed").allMatches(analysis);
      expect(nullable, hasLength(1), reason: analysis);
    });
  });
}
