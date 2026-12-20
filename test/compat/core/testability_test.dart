// `Testability` of the AngularDart compatibility layer, provided to the
// application's injector (testability_browser_test.dart: its JavaScript API).
import 'dart:async';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:test/test.dart';

import 'testability_test.ngx.dart' as ng;

@GenerateInjector([
  testabilityProvider,
  FactoryProvider(NgZone, createZone),
])
final InjectorFactory testInjector = ng.testInjector$Injector;

NgZone createZone() => NgZone();

void main() {
  late NgZone zone;
  late Testability testability;

  setUp(() {
    zone = NgZone();
    testability = Testability(zone);
  });

  test('testabilityProvider provides the services', () {
    final injector = testInjector(const Injector.empty());
    final testability = injector.provideType<Testability>(Testability);
    expect(testability.isStable, isTrue);
    final registry = injector.provideType<TestabilityRegistry>(TestabilityRegistry);
    final root = Object();
    registry.registerApplication(root, testability);
    expect(registry.testabilityFor(root), same(testability));
    expect(registry.testabilityFor(Object()), isNull);
    expect(registry.allTestabilities, [testability]);
  });

  test('whenStable is never synchronous', () async {
    var called = false;
    testability.whenStable(() => called = true);
    expect(called, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(called, isTrue);
  });

  test('is not stable while the zone runs code', () {
    zone.run(() => expect(testability.isStable, isFalse));
    expect(testability.isStable, isTrue);
  });

  test('whenStable waits for the timers of the zone', () async {
    final log = <String>[];
    final done = Completer<void>();
    zone.run(() => Timer(const Duration(milliseconds: 5), () => log.add('timer')));
    expect(testability.isStable, isFalse);
    testability
      ..whenStable(() {
        log.add('first');
        done.complete();
      })
      ..whenStable(() => log.add('second'));
    await done.future;
    expect(log, ['timer', 'second', 'first']);

    // And again after new work.
    final again = Completer<void>();
    zone.run(() => Timer(const Duration(milliseconds: 5), () => log.add('timer 2')));
    testability.whenStable(again.complete);
    await again.future;
    expect(log.last, 'timer 2');
  });
}
