// Port of angular/packages/core/test/testability/testability_spec.ts (without
// the list of pending macrotasks, which needs Zone.js' task tracking zone).
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/testability.dart' show setTestabilityGetter;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

class _NoopGetTestability implements GetTestability {
  int added = 0;

  @override
  void addToWindow(TestabilityRegistry registry) => added++;

  @override
  Testability? findTestabilityInTree(TestabilityRegistry registry, Object? element, bool findInAncestors) => null;
}

Future<void> timeout([int ms = 0]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  registerTestBedHooks(setUp, tearDown);
  late _NoopGetTestability getter;
  late TestabilityRegistry registry;
  late Testability testability;
  late PendingTasks pendingTasks;
  late NgZone ngZone;
  late List<String> log;

  void configure({required bool zone}) {
    getter = _NoopGetTestability();
    registry = TestabilityRegistry();
    log = [];
    TestBed.configureTestingModule(providers: [
      if (zone) provideZoneChangeDetection(),
      ValueProvider(TestabilityRegistry, registry),
      ValueProvider(TESTABILITY_GETTER, getter),
      FactoryProvider(
          Testability,
          () => Testability(inject<NgZone>(NgZone), inject<TestabilityRegistry>(TestabilityRegistry),
              inject<GetTestability>(TESTABILITY_GETTER))),
    ]);
    testability = TestBed.inject<Testability>(Testability);
    pendingTasks = TestBed.inject<PendingTasks>(PendingTasks);
    ngZone = TestBed.inject<NgZone>(NgZone);
  }

  // The getter is shared by every registry.
  tearDown(() => setTestabilityGetter(null));

  group('TestabilityRegistry', () {
    late Testability other;
    setUp(() {
      configure(zone: false);
      other = TestBed.runInInjectionContext(() => Testability(ngZone, registry, getter));
    });

    test('publishes the hooks once', () => expect(getter.added, 1));

    test('removes a testability when unregistering its application', () {
      registry
        ..registerApplication('1', testability)
        ..registerApplication('2', other)
        ..unregisterApplication('2');
      expect(registry.getAllTestabilities(), [same(testability)]);
      expect(registry.getAllRootElements(), ['1']);
      expect(registry.getTestability('1'), same(testability));
      expect(registry.getTestability('2'), isNull);
    });

    test('remains the same when unregistering an unknown application', () {
      registry
        ..registerApplication('1', testability)
        ..registerApplication('2', other)
        ..unregisterApplication('3');
      expect(registry.getAllTestabilities(), [same(testability), same(other)]);
    });

    test('removes all of them', () {
      registry
        ..registerApplication('1', testability)
        ..unregisterAllApplications();
      expect(registry.getAllTestabilities(), isEmpty);
    });
  });

  for (final zone in [false, true]) {
    group('Testability ${zone ? 'with zones' : 'without zones'}', () {
      setUp(() => configure(zone: zone));

      test('calls back when already stable, not synchronously', () async {
        testability.whenStable(() => log.add('done'), const Duration(milliseconds: 200));
        expect(log, isEmpty);
        await timeout();
        expect(log, ['done']);
      });

      test('waits for the pending tasks', () async {
        final removeTask = pendingTasks.add();
        testability.whenStable(() => log.add('done'));
        await timeout();
        expect(testability.isStable(), isFalse);
        expect(log, isEmpty);
        removeTask();
        expect(log, isEmpty);
        await timeout(50);
        expect(testability.isStable(), isTrue);
        expect(log, ['done']);
        testability.whenStable(() => log.add('again'));
        await timeout();
        expect(log, ['done', 'again']);
      });

      test('calls back after the timeout, once', () async {
        final removeTask = pendingTasks.add();
        testability.whenStable(() => log.add('done'), const Duration(milliseconds: 10));
        await timeout(30);
        expect(log, ['done']);
        removeTask();
        await timeout(50);
        expect(log, ['done']);
      });

      test('cancels the timeout when stable', () async {
        testability.whenStable(() => log.add('done'), const Duration(milliseconds: 10));
        await timeout(30);
        expect(log, ['done']);
      });
    });
  }

  group('Testability with zones', () {
    setUp(() => configure(zone: true));

    test('waits for the timers of the zone', () async {
      ngZone.run(() => Timer(const Duration(milliseconds: 25), () => log.add('timer')));
      testability.whenStable(() => log.add('done'));
      await timeout(5);
      expect(log, isEmpty);
      await timeout(50);
      expect(log, ['timer', 'done']);
    });

    test('calls back when the timers are canceled', () async {
      final timer = ngZone.run(() => Timer(const Duration(seconds: 10), () {}));
      testability.whenStable(() => log.add('done'));
      await timeout(5);
      expect(log, isEmpty);
      ngZone.run(timer.cancel);
      await timeout(5);
      expect(log, ['done']);
    });

    test('calls back outside of the zone', () async {
      ngZone.run(() => testability.whenStable(() => log.add('${NgZone.isInAngularZone()}')));
      await timeout(5);
      expect(log, ['false']);
    });
  });
}
