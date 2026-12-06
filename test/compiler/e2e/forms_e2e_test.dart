// End-to-end: forms in templates compiled by the ngx builder (port of parts
// of Angular's template_integration_spec, reactive_integration_spec,
// value_accessor_integration_spec and signal forms' interop.spec): the
// fixture is rendered on the server, then with browser semantics over the
// server DOM, where it dispatches DOM events and checks the model/DOM sync.
// The fixture prints one `PASS|FAIL <scenario> <check>` line per check.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  late List<String> lines;
  late String serverHtml;

  setUpAll(() async {
    dir = setUpFixture('fixture_forms');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) {
      fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}');
    }
    final out = (run.stdout as String).replaceAll('\r\n', '\n');
    final sep = out.indexOf('---\n');
    lines = out.substring(0, sep).split('\n').where((l) => l.startsWith('PASS ') || l.startsWith('FAIL ')).toList();
    serverHtml = out.substring(sep + 4);
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  void expectScenario(String name, {required int checks}) {
    final mine = lines.where((l) => l.split(' ')[1] == name).toList();
    final failures = mine.where((l) => l.startsWith('FAIL ')).toList();
    expect(failures, isEmpty, reason: failures.join('\n'));
    expect(mine.length, checks, reason: 'checks run:\n${mine.join('\n')}');
  }

  test('template-driven forms: ngModel, ngModelGroup, validators, ngSubmit, accessors, viewProviders',
      () => expectScenario('td', checks: 25));

  test('reactive forms: formGroup, formControlName, formGroupName, formArrayName, formControl',
      () => expectScenario('reactive', checks: 12));

  test('signal forms: [formField] on native, custom and ControlValueAccessor hosts',
      () => expectScenario('signal', checks: 20));

  test('server rendering writes the model into the controls', () {
    expect(serverHtml, contains('id="first"'));
    expect(serverHtml, contains('value="Nancy"'));
    expect(serverHtml, contains('value="Bess"'));
    expect(serverHtml, contains('value="Paris"'));
    expect(serverHtml, contains('value="Ann"'));
    expect(serverHtml, matches(RegExp(r'class="stars"[^>]*>2<')));
  });
}
