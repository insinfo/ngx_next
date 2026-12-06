// End-to-end: a component written in the classic AngularDart style
// (`*ngIf` / `*ngFor` from `imports: [CommonModule]`, plain mutable fields,
// no signals) compiled by the ngx builder. Event handlers mark the view
// dirty, so mutating a plain field in a handler updates the DOM without
// zones, as in zoneless Angular.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

const _app = r"""
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

class Task {
  Task(this.id, this.title);
  final int id;
  final String title;
}

@Component(
  selector: 'app-list',
  imports: [CommonModule],
  template: '''
    <ul *ngIf="tasks.isNotEmpty">
      <li *ngFor="let task of tasks; let i = index; trackBy: trackById">{{ i + 1 }} - {{ task.title | uppercase }}</li>
    </ul>
    <p *ngIf="tasks.isEmpty">No tasks.</p>
    <button (click)="add('third')">add</button>
    <button (click)="tasks.clear()">clear</button>
  ''',
)
class ListComponent {
  List<Task> tasks = [Task(1, 'first'), Task(2, 'second')];

  void add(String title) => tasks.add(Task(tasks.length + 1, title));

  // TODO(compiler): `(int index, Task task)` once generic directives get
  // their type arguments inferred from the bound inputs (Angular's TCB
  // infers `NgForOf<T>` from `ngForOf`); they are instantiated to bounds.
  Object? trackById(int index, Object? task) => (task as Task).id;
}
""";

const _main = r"""
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

/// A server renderer that keeps the listeners so the test can click.
class ClickRenderer extends ServerRenderer {
  ClickRenderer(super.document);

  final listeners = <(Object, String, void Function(DomEvent))>[];

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback) {
    final entry = (target, eventName, callback);
    listeners.add(entry);
    return () => listeners.remove(entry);
  }

  void click(int button) {
    final buttons = [for (final l in listeners) if (l.$2 == 'click') l];
    buttons[button].$3(_ClickEvent());
  }
}

class _ClickEvent implements DomEvent {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

String body(SDocument doc) => doc.body.outerHtml
    .replaceAll('<!---->', '')
    .replaceAll(RegExp(r' _ng(host|content)-[\w-]+=""'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

Future<void> main() async {
  final doc = SDocument();
  doc.body.appendChild(SElement('app-list'));
  final renderer = ClickRenderer(doc);
  final app = await createApplicationRef(renderer: renderer, platformId: 'browser', document: doc);
  app.bootstrap(ListComponentNgDef);
  await app.whenStable();
  print(body(doc));
  print('---');
  renderer.click(0);
  await app.whenStable();
  print(body(doc));
  print('---');
  renderer.click(1);
  await app.whenStable();
  print(body(doc));
}
""";

void main() {
  late Directory dir;
  late List<String> out;

  setUpAll(() async {
    dir = setUpPackage({'lib/app.dart': _app, 'bin/main.dart': _main});
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) {
      final gen = File('${dir.path}/lib/app.ngx.dart');
      fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}\n${gen.existsSync() ? gen.readAsStringSync() : ''}');
    }
    out = (run.stdout as String).replaceAll('\r\n', '\n').split('---\n');
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  test('renders *ngIf / *ngFor with index, trackBy and a pipe', () {
    expect(out[0], contains('<li>1 - FIRST</li>'));
    expect(out[0], contains('<li>2 - SECOND</li>'));
    expect(out[0], isNot(contains('No tasks.')));
  });

  test('mutating a plain field in an event handler updates the view', () {
    expect(out[1], contains('<li>3 - THIRD</li>'));
  });

  test('the *ngIf branches switch', () {
    expect(out[2], isNot(contains('<li>')));
    expect(out[2], contains('<p>No tasks.</p>'));
  });
}
