// Outputs whose declaration does not tell whether they are an `OutputRef` or
// a `Stream`: `outputs: [...]`, members without a type, subclasses.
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
      'lib/emitter.dart': r'''
import 'dart:async';
import 'package:ngx_next/core.dart';

class CustomEmitter extends EventEmitter<int> {}

OutputEmitterRef<int> make() => OutputEmitterRef<int>();

@Component(
  selector: 'emitter-cmp',
  template: '',
  outputs: ['listed', 'getter: renamed', 'click'],
)
class Emitter {
  final listed = EventEmitter<int>();
  final _strings = StreamController<String>.broadcast(sync: true);
  Stream<String> get getter => _strings.stream;
  final click = CustomEmitter();

  @Output()
  final custom = CustomEmitter();
  @Output()
  late final untyped = _strings.stream;
  @Output()
  late final mapped = listed.map((e) => 'm$e');
  @Output()
  final made = make();

  void fire() {
    made.emit(4);
    fireStreams();
  }

  void fireStreams() {
    listed.add(1);
    custom.add(2);
    click.add(3);
    _strings.add('text');
  }
}
''',
      'lib/app.dart': r'''
import 'package:ngx_next/core.dart';
import 'emitter.dart';

@Component(
  selector: 'app-root',
  template: r"""<emitter-cmp (listed)="log($event + 10)" (renamed)="log($event.length)" (click)="log($event)"
    (custom)="log($event + 20)" (untyped)="log($event.toUpperCase())" (mapped)="log($event.length)" (made)="log($event + 30)"/>""",
  imports: [Emitter],
)
class App {
  @ViewChild(Emitter)
  Emitter? emitter;
  final logs = <String>[];
  void log(Object? event) => logs.add('$event');
}
''',
      'bin/main.dart': '''
import 'package:ngx_next/testing.dart';
import 'package:fixture/app.ngx.dart';

Future<void> main() async {
  final fixture = TestBed.createComponent(AppNgDef)..detectChanges();
  final app = fixture.componentInstance;
  app.emitter!.fire();
  await Future<void>.delayed(Duration.zero);
  print((app.logs..sort()).join(' '));
  app.logs.clear();
  fixture.destroy();
  app.emitter!.fireStreams();
  await Future<void>.delayed(Duration.zero);
  print(app.logs.length);
}
''',
    });
    stats = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  test('builds', () => expect(stats.diagnostics, isEmpty));

  test('the handlers get typed events until the view is destroyed', () async {
    final result = await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect((result.stdout as String).trim().split(RegExp('\r?\n')), ['11 2 22 3 34 4 TEXT', '0']);
  });
}
