// Port of angular/packages/animations/test/animation_player_spec.ts.
import 'dart:async';

import 'package:ngx_next/src/animations/players/animation_player.dart';
import 'package:test/test.dart';

/// `await Promise.resolve()`: lets the already scheduled microtasks run.
Future<void> flushMicrotask() => Future<void>.microtask(() {});

void main() {
  group('NoopAnimationPlayer', () {
    test('should finish after the next microtask once started', () async {
      final log = <String>[];

      final player = NoopAnimationPlayer();
      player.onStart(() => log.add('started'));
      player.onDone(() => log.add('done'));
      await flushMicrotask();

      expect(log, <String>[]);
      player.play();
      expect(log, ['started']);

      await flushMicrotask();
      expect(log, ['started', 'done']);
    });

    test('should fire all callbacks when destroyed', () {
      final log = <String>[];

      final player = NoopAnimationPlayer();
      player.onStart(() => log.add('started'));
      player.onDone(() => log.add('done'));
      player.onDestroy(() => log.add('destroy'));
      expect(log, <String>[]);

      player.destroy();
      expect(log, ['started', 'done', 'destroy']);
    });

    test('should fire start/done callbacks manually when called directly', () async {
      final log = <String>[];

      final player = NoopAnimationPlayer();
      player.onStart(() => log.add('started'));
      player.onDone(() => log.add('done'));
      await flushMicrotask();

      player.triggerCallback('start');
      expect(log, ['started']);

      player.play();
      expect(log, ['started']);

      player.triggerCallback('done');
      expect(log, ['started', 'done']);

      player.finish();
      expect(log, ['started', 'done']);

      await flushMicrotask();
      expect(log, ['started', 'done']);
    });

    test('should fire off start callbacks before triggering the finish callback', () async {
      final log = <String>[];

      final player = NoopAnimationPlayer();
      player.onStart(() {
        scheduleMicrotask(() => log.add('started'));
      });
      player.onDone(() => log.add('done'));
      expect(log, <String>[]);

      player.play();
      expect(log, <String>[]);

      await flushMicrotask();
      expect(log, ['started', 'done']);
    });
  });
}
