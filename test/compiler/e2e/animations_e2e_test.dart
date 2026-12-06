// End-to-end: `animate.enter` / `animate.leave` and legacy `@trigger`
// animations compiled by the ngx builder, run on the VM over the server DOM
// with the mock native animation platform and the mock animation driver,
// then compiled for the browser with dart2js.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  late List<String> out;

  setUpAll(() async {
    dir = setUpFixture('fixture_animations');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin', 'web'])).build();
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

  test('generated code calls the animation instructions', () {
    final gen = File('${dir.path}/lib/app.ngx.dart').readAsStringSync();
    expect(gen, contains("ngx.animateEnter(this, e"));
    expect(gen, contains("'fade-in');"));
    expect(gen, contains('ngx.animateLeave(this, e'));
    expect(gen, contains('() => ctx.enterClass()'));
    expect(gen, contains(r'ngx.animateLeaveListener(this, e'));
    expect(gen, contains('static final Object _lk'));
    // Host bindings.
    expect(gen, contains("ngx.animateEnter(view, hostElement, 'host-in');"));
    expect(gen, contains('ngx.animateLeaveListener(view, hostElement, _lk,'));
    expect(gen, contains("r.setProperty(hostElement, '@hostTrigger',"));
    // Legacy bindings and listeners.
    expect(gen, contains("'@openClose',"));
    expect(gen, contains("'@.disabled',"));
    expect(gen, contains("ngx.listenLegacyAnimation(this, r, e"));
    expect(gen, contains("'@openClose.done'"));
    expect(gen, contains('animations: ['));
    // `animate.*` static attributes are not rendered as attributes.
    expect(gen, isNot(contains("'animate.enter'")));
  });

  test('animate.enter adds the classes until the longest animation ends', () {
    final lines = out[0].split('\n');
    expect(lines[0], 'renderer AnimationRendererFactory');
    expect(lines[1], 'enter div.ng-star-inserted.fade-in p.ng-star-inserted.slide-in');
    expect(lines[2], 'entered entered SElement');
    // Classes without animation are removed at the next frame.
    expect(lines[3], 'frame div.ng-star-inserted.fade-in p.ng-star-inserted');
    expect(lines[4], 'enter done div.ng-star-inserted');
  });

  test('animate.leave defers the removal until the animation ends', () {
    expect(out[1].split('\n'), [
      'leaving div.ng-star-inserted.fade-out',
      'left gone',
      'bound leaving p.ng-star-inserted.slide-out.fast',
      'bound left gone',
      '',
    ]);
  });

  test('(animate.leave) functions and host bindings remove on animationComplete', () {
    expect(out[2].split('\n'), [
      'fn entered SElement,leaving span.ng-star-inserted',
      'fn done gone',
      'host host leave h true',
      'host done false',
      '',
    ]);
  });

  test('@for items leave with the fallback timer', () {
    expect(out[3].split('\n'), ['for true 3', 'for done 2 false', '']);
  });

  test('legacy triggers: states, transitions, callbacks, :enter/:leave, @.disabled', () {
    final lines = out[4].split('\n');
    // Initial states, host trigger and `:enter` (not under @.disabled).
    expect(lines[0], 'panel height: 100px; players=legacy-cmp:10,p:50');
    expect(lines[1], startsWith('players legacy-cmp:10,div:100 log '));
    expect(lines[1], endsWith('openClose.start open->closed'));
    expect(lines[2], startsWith('panel height: 0px; log '));
    expect(lines[2], endsWith('openClose.start open->closed,openClose.done open->closed'));
    expect(lines[3], startsWith('fade p.'));
    expect(lines[3], contains('ng-animating'));
    expect(lines[3], endsWith('players p:50'));
    expect(lines[4], 'fade done gone log fade.done null->void');
    expect(out[5], 'destroyed\n');
  });

  test('server: animations are no-op', () {
    final lines = out[6].split('\n');
    expect(lines[0], 'server NoopAnimationDriver NoopAnimations');
    expect(lines[1], isNot(contains('fade-in')));
    expect(lines[1], contains('<div id="panel" class="ng-tns-'));
    expect(lines[1], contains('style="height: 100px;">panel</div>'));
  });

  test('ANIMATIONS_DISABLED skips enter and leave animations', () {
    expect(out[7].split('\n'), ['disabled enter div.ng-star-inserted false', 'disabled leave gone gone ', '']);
  });

  test('provideAnimationsAsync loads the animation code on demand', () {
    expect(out[8].split('\n'), [
      'async AsyncAnimationRendererFactory null',
      'async loaded height: 100px;',
      startsWith('async closed height: 0px; '),
      '',
    ]);
    expect(out[8], contains('openClose.done open->closed'));
  });

  test('re-entering nodes cancel leaving ones; @for moves do not animate', () {
    expect(out[9].split('\n'), [
      'toggle leaving 1',
      'toggle again div.ng-star-inserted.fade-in',
      'moved c,b,a',
      '',
    ]);
  });

  test('compiles for the browser with dart2js, with a deferred animations part', () async {
    final js = '${dir.path}/build/main.dart.js';
    final result = await Process.run(
        Platform.resolvedExecutable, ['compile', 'js', '-O1', '-o', js, 'web/main.dart'],
        workingDirectory: dir.path);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(File(js).existsSync(), isTrue);
    final parts = Directory('${dir.path}/build').listSync().where((f) => f.path.endsWith('.part.js'));
    expect(parts, isNotEmpty, reason: 'provideAnimationsAsync must load the engine from a deferred part');
  });
}
