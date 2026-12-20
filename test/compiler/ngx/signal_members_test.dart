// Members recognized by the function that initializes them: through an import
// prefix (`ng.input`, `ng.EventEmitter`), and the writable signals a two-way
// binding sets, wherever they are declared.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

void main() {
  late Directory dir;
  late BuildStats stats;

  setUpAll(() {
    dir = setUpPackage({
      'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\n',
      'lib/prefixed.dart': r'''
import 'package:ngx_next/core.dart' as ng;

@ng.Component(selector: 'prefixed-cmp', template: '{{ a() }} {{ b() }}<i #z></i>')
class Prefixed {
  final a = ng.input(0);
  final b = ng.model<int>(1);
  final c = ng.input.required<int>();
  final plain = ng.output<int>();
  @ng.Output()
  final legacy = ng.EventEmitter<int>();
  final z = ng.viewChild<Object?>('z');
  final content = ng.contentChildren<Object?>('q');

  @ng.HostListener('click')
  void change() {
    plain.emit(1);
    legacy.emit(2);
    b.set(b() + 100);
  }
}
''',
      'lib/state.dart': r'''
import 'package:ngx_next/core.dart' as core;

class Todo {
  final done = core.signal(3);
  int raw = 4;
  final core.WritableSignal<int> typed = core.signal(5);
  late final int assigned;
}

core.WritableSignal<int> make() => core.signal(7);

class State {
  final todo = Todo();
  final todos = [Todo()];
  final current = core.signal(Todo());
  final Map<String, Todo> byName = {'a': Todo()};
  core.WritableSignal<int> get getter => count;
  final count = core.signal(6);
  final made = make();
  // The declaration does not tell its type.
  final unknown = make;
}

abstract class Base {
  final inherited = core.signal(8);
  int plain = 9;
  // ignore: prefer_typing_uninitialized_variables
  final untyped = [core.signal(10)].first;
}
''',
      'lib/app.dart': '''
import 'package:ngx_next/core.dart';
import 'prefixed.dart';
import 'state.dart';

@Component(
  selector: 'app-root',
  template: r"""
<prefixed-cmp [a]="5" [c]="0" [(b)]="inherited" (plain)="log(\$event)" (legacy)="log(\$event)"><u #q></u></prefixed-cmp>
<prefixed-cmp [c]="0" [(b)]="plain"/>
<prefixed-cmp [c]="0" [(b)]="this.own"/>
<prefixed-cmp [c]="0" [(b)]="untyped"/>
<prefixed-cmp [c]="0" [(b)]="state.count"/>
<prefixed-cmp [c]="0" [(b)]="state.getter"/>
<prefixed-cmp [c]="0" [(b)]="state.made"/>
<prefixed-cmp [c]="0" [(b)]="state.todo.done"/>
<prefixed-cmp [c]="0" [(b)]="state.todo.raw"/>
<prefixed-cmp [c]="0" [(b)]="state.current().done"/>
<prefixed-cmp [c]="0" [(b)]="state.byName['a']!.typed"/>
@for (todo of state.todos; track todo) {
  @let same = todo;
  <prefixed-cmp [c]="0" [(b)]="todo.done"/><prefixed-cmp [c]="0" [(b)]="same.raw"/><prefixed-cmp [c]="0" [(b)]="same.typed"/>
}
@if (state.current(); as current) { <prefixed-cmp [c]="0" [(b)]="current.typed"/> }
""",
  imports: [Prefixed],
)
class App extends Base {
  final own = signal(11);
  final state = State();
  final logs = <Object?>[];
  void log(Object? event) => logs.add(event);
}
''',
      'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/app.ngx.dart';

void main() {
  final fixture = TestBed.createComponent(AppNgDef)..detectChanges();
  final app = fixture.componentInstance, state = app.state;
  for (final host in querySelectorAll(fixture.nativeElement, 'prefixed-cmp')) {
    dispatchEvent(host, 'click');
  }
  print(app.logs);
  print([app.inherited(), app.plain, app.untyped(), app.own()]);
  print([state.count(), state.made()]);
  print([state.todo.done(), state.todo.raw, state.current().done(), state.byName['a']!.typed()]);
  print([state.todos[0].done(), state.todos[0].raw, state.todos[0].typed(), state.current().typed()]);
  fixture.changeDetectorRef.markForCheck();
  fixture.detectChanges();
  print([for (final host in querySelectorAll(fixture.nativeElement, 'prefixed-cmp')) textContentOf(host)].join(' | '));
}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  test('builds', () => expect(stats.diagnostics, isEmpty));

  test('the bindings read and write the signals', () async {
    final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect((result.stdout as String).trim().split(RegExp('\r?\n')), [
      '[1, 2]',
      '[108, 109, 110, 111]',
      '[106, 107]',
      '[103, 104, 103, 105]',
      '[103, 104, 105, 105]',
      '5 108 | 0 109 | 0 111 | 0 110 | 0 106 | 0 106 | 0 107 | 0 103 | 0 104 | 0 103 | 0 105 | 0 103 | 0 104 | 0 105 | 0 105',
    ]);
  });
}
