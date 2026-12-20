// Port of angular/packages/zone.js/test/zone-spec/long-stack-trace-zone.spec.ts
// and of the long stack trace cases of core/test/zone/ng_zone_spec.ts. Not
// ported: `Error.stackTraceLimit` and the writable `Error.stack` of
// JavaScript.
import 'dart:async';

import 'package:ngx_next/src/core/zone/ng_zone.dart';
import 'package:test/test.dart';

void main() {
  late NgZone zone;
  late List<(Object, StackTrace)> log;

  void create({required bool long}) {
    log = [];
    zone = NgZone(enableLongStackTrace: long);
    listenToNgZoneErrors(zone, (error, stackTrace) => log.add((error, stackTrace)));
  }

  setUp(() => create(long: true));

  /// Completes when the tasks of [fn] have run.
  Future<void> run(void Function() fn) async {
    zone.run(fn);
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }

  void expectElapsed(StackTrace stackTrace, int count) =>
      expect('_Elapsed_'.allMatches('$stackTrace'), hasLength(count), reason: '$stackTrace');

  test('should produce long stack traces', () async {
    await run(() => Timer.run(() => Timer.run(() => throw StateError('Hello'))));
    final (error, stackTrace) = log.single;
    expect(error, isStateError);
    expectElapsed(stackTrace, 2);
    // This file: where it was thrown, and where each timer was created.
    expect('long_stack_trace_test.dart'.allMatches('$stackTrace').length, greaterThanOrEqualTo(3));
    expect('$stackTrace', isNot(contains('zone/long_stack_trace.dart')));
  }, testOn: 'vm');

  test('should produce long stack traces (when using microtasks)', () async {
    await run(() => scheduleMicrotask(() => scheduleMicrotask(() => throw StateError('ddd'))));
    expectElapsed(log.single.$2, 2);
  });

  test('should disable long stack traces', () async {
    create(long: false);
    await run(() => Timer.run(() => Timer.run(() => throw StateError('ccc'))));
    expectElapsed(log.single.$2, 0);
  });

  test('should produce long stack traces for event listeners', () async {
    late void Function(String) click;
    late void Function(String) enter;
    zone.run(() {
      click = bindEventListenerToZone((String e) => throw StateError(e));
      Timer.run(() => enter = bindEventListenerToZone((String e) => throw StateError(e)));
    });
    await Future<void>.delayed(const Duration(milliseconds: 5));
    click('click');
    enter('mouseenter');
    expect([for (final (e, _) in log) (e as StateError).message], ['click', 'mouseenter']);
    expectElapsed(log[0].$2, 1);
    expectElapsed(log[1].$2, 2);
  });

  test('should produce long stack traces when has uncaught error in a future', () async {
    await run(() => Timer.run(() {
          final completer = Completer<void>();
          Timer.run(() => completer.completeError(StateError('Hello Future'), StackTrace.current));
          completer.future.then((_) => fail('should not get here'));
        }));
    expectElapsed(log.single.$2, 2);
  });

  test('should produce long stack traces of async functions', () async {
    Future<void> inner() async {
      await null;
      throw StateError('async');
    }

    await run(() => Timer.run(() async => inner()));
    expect('_Elapsed_'.allMatches('${log.single.$2}').length, greaterThanOrEqualTo(2));
  });

  test('an error thrown in the zone by no task has its own stack trace', () {
    zone.runGuarded(() => throw StateError('sync'));
    expectElapsed(log.single.$2, 0);
  });

  test('keeps the trace of the callback that threw the error', () async {
    await run(() => Timer.run(() {
          try {
            zone.run(() => throw StateError('a'));
          } on StateError {
            // Handled: no other error gets its trace.
          }
          Timer.run(() => throw StateError('b'));
        }));
    expectElapsed(log.single.$2, 2);
  });

  test('keeps a limited number of tasks', () async {
    var n = 0;
    void again() => n++ < 30 ? scheduleMicrotask(again) : throw StateError('end');
    await run(again);
    expectElapsed(log.single.$2, 10);
  });

  test('without listeners, the error goes to the parent zone with the long stack trace', () async {
    StackTrace? received;
    await runZonedGuarded(() async {
      NgZone(enableLongStackTrace: true).run(() => Timer.run(() => throw StateError('x')));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }, (_, stackTrace) => received = stackTrace);
    expectElapsed(received!, 1);
  });
}
