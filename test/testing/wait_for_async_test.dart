// Port of the specs of zone.js' test/zone-spec/async-test.spec.ts that apply
// to Dart zones.
import 'dart:async';

import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

void main() {
  late List<String> log;
  setUp(() => log = []);

  Future<void> run(FutureOr<void> Function() body) => waitForAsync(body)().then((_) => log.add('finished'));

  test('finishes after a synchronous test', () async {
    await run(() => log.add('sync'));
    expect(log, ['sync', 'finished']);
  });

  test('waits for timers', () async {
    await run(() {
      Timer(const Duration(milliseconds: 10), () {
        log.add('first');
        Timer(const Duration(milliseconds: 10), () => log.add('second'));
      });
    });
    expect(log, ['first', 'second', 'finished']);
  });

  test('waits for microtasks, and both kinds of tasks in any order', () async {
    await run(() {
      scheduleMicrotask(() {
        log.add('microtask');
        Timer(const Duration(milliseconds: 5), () {
          log.add('timer');
          Future<void>.value().then((_) => log.add('future'));
        });
      });
    });
    expect(log, ['microtask', 'timer', 'future', 'finished']);
  });

  test('waits for nested zones', () async {
    await run(() => Zone.current.fork().run(() => Timer(const Duration(milliseconds: 5), () => log.add('nested'))));
    expect(log, ['nested', 'finished']);
  });

  test('waits for the returned future, completed outside of the zone', () async {
    final completer = Completer<void>();
    Timer(const Duration(milliseconds: 20), () {
      log.add('completed');
      completer.complete();
    });
    await run(() => completer.future);
    expect(log, ['completed', 'finished']);
  });

  test('does not wait for cancelled timers', () async {
    await run(() {
      Timer(const Duration(minutes: 1), () {}).cancel();
      // Not `timer.tick`, which skips the periods missed on a busy machine.
      var ticks = 0;
      Timer.periodic(const Duration(milliseconds: 1), (timer) {
        log.add('tick ${++ticks}');
        if (ticks == 2) timer.cancel();
      });
    });
    expect(log, ['tick 1', 'tick 2', 'finished']);
  });

  group('fails', () {
    final error = StateError('failed');
    for (final (name, body) in <(String, FutureOr<void> Function())>[
      ('with a synchronous error', () => throw error),
      ('with an error of a timer', () => Timer.run(() => throw error)),
      ('with an unhandled future error', () => unawaited(Future<void>.error(error))),
      ('with the error of the returned future', () => Future<void>.error(error)),
    ]) {
      test(name, () async {
        await expectLater(run(body), throwsA(same(error)));
        expect(log, isEmpty);
      });
    }
  });
}
