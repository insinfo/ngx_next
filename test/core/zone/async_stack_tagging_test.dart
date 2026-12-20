// Port of angular/packages/core/test/zone/async-tagging-console.spec.ts.
// XMLHttpRequest and addEventListener are not patched in Dart: the callbacks
// bound to the zone cover them. The SDK registers the callback of a timer
// twice (`Zone.bindCallbackGuarded`, then the root zone), each with its task.
import 'dart:async';

import 'package:ngx_next/src/core/zone/async_stack_tagging.dart';
import 'package:test/test.dart';

void main() {
  late List<String> created;
  late int started, finished;
  late Zone zone;

  setUp(() {
    created = [];
    started = finished = 0;
    zone = AsyncStackTagging((name) {
      created.add(name);
      return (f) {
        started++;
        f();
        finished++;
      };
    }).fork(Zone.current);
  });

  test('timer', () async {
    zone.run(() => Timer(Duration.zero, () {}));
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(created.toSet(), {'Zone - callback'});
    expect((started, finished), (created.length, created.length));
  });

  test('cancelled timer', () async {
    zone.run(() => Timer(Duration.zero, () {}).cancel());
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(created.toSet(), {'Zone - callback'});
    expect((started, finished), (0, 0));
  });

  test('periodic timer', () async {
    final done = Completer<void>();
    zone.run(() {
      var count = 0;
      Timer.periodic(const Duration(milliseconds: 1), (timer) {
        if (++count < 2) return;
        timer.cancel();
        Zone.root.run(done.complete);
      });
    });
    await done.future;
    await Future<void>.delayed(Duration.zero);
    expect(created.toSet(), {'Zone - callback'});
    expect((started, finished), (2 * created.length, 2 * created.length));
  });

  test('future', () async {
    final future = Future<int>.value(1);
    zone.run(() => future.then((_) {}));
    await Future<void>.delayed(Duration.zero);
    expect(created, isNotEmpty);
    expect(started, finished);
    expect(started, isPositive);
  });

  test('a bound event listener', () {
    final events = <Object>[];
    final listener = zone.bindUnaryCallback<int, Object>((event) {
      events.add(event);
      return events.length;
    });
    expect([listener('a'), listener('b')], [1, 2]);
    expect(events, ['a', 'b']);
    expect((created.length, started, finished), (1, 2, 2));
  });

  test('errors keep their identity and stack trace', () {
    final error = StateError('x');
    final stackTrace = StackTrace.fromString('where');
    final callback = zone.bindCallback<void>(() => Error.throwWithStackTrace(error, stackTrace));
    try {
      callback();
      fail('should throw');
    } catch (e, s) {
      expect(e, same(error));
      expect('$s', contains('where'));
    }
    expect((started, finished), (1, 1));
  });
}
