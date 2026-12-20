// End-to-end: a classic AngularDart-style component (`imports:
// [CommonModule]`, plain mutable fields, no signals) compiled by the ngx
// builder, mutating its fields in a `Timer`, a `Future` and a stream
// listener. With `provideZoneChangeDetection()` the NgZone ticks when those
// callbacks leave it and the DOM updates; without it (zoneless, the
// default) nothing notifies the scheduler and the DOM keeps its first
// render, as in Angular.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

const _app = r"""
import 'dart:async';

import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-clock',
  imports: [CommonModule],
  // Mutated by Timer / Future / stream callbacks: checked by the zone, as
  // before OnPush was the default.
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
    <p>{{ status }}</p>
    <ul><li *ngFor="let item of items">{{ item }}</li></ul>
    <span *ngIf="done">done</span>
  ''',
)
class ClockComponent implements OnInit {
  String status = 'waiting';
  List<String> items = [];
  bool done = false;

  @override
  void ngOnInit() {
    Timer(const Duration(milliseconds: 10), () {
      status = 'timer fired';
      items.add('timer');
    });
    Future<void>.delayed(const Duration(milliseconds: 20)).then((_) {
      items.add('future');
    });
    final controller = StreamController<String>();
    controller.stream.listen((value) {
      items.add(value);
      done = true;
    });
    Timer(const Duration(milliseconds: 30), () => controller.add('stream'));
  }
}
""";

const _main = r"""
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

String body(SDocument doc) => doc.body.outerHtml
    .replaceAll('<!---->', '')
    .replaceAll(RegExp(r' _ng(host|content)-[\w-]+=""'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

Future<void> run(List<Object> providers) async {
  final doc = SDocument();
  doc.body.appendChild(SElement('app-clock'));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: 'browser',
    document: doc,
    providers: providers,
  );
  app.bootstrap(ClockComponentNgDef);
  print(body(doc));
  print('---');
  // With zones, the pending timers keep the application unstable.
  await app.whenStable();
  // Without zones, whenStable does not wait for them: wait for them here.
  await Future<void>.delayed(const Duration(milliseconds: 100));
  print(body(doc));
  print('---');
  app.destroy();
}

Future<void> main() async {
  await run([provideZoneChangeDetection()]);
  await run(const []);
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

  test('first render', () {
    expect(out[0], contains('<p>waiting</p>'));
    expect(out[0], contains('<ul></ul>'));
  });

  test('with provideZoneChangeDetection, Timer / Future / stream callbacks update the DOM', () {
    expect(out[1], contains('<p>timer fired</p>'));
    expect(out[1], contains('<li>timer</li><li>future</li><li>stream</li>'));
    expect(out[1], contains('<span>done</span>'));
  });

  test('zoneless (default), the same callbacks do not update the DOM', () {
    expect(out[2], contains('<p>waiting</p>'));
    expect(out[3], contains('<p>waiting</p>'));
    expect(out[3], contains('<ul></ul>'));
    expect(out[3], isNot(contains('done')));
  });
}
