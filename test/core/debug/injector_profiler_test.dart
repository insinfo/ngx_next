import 'package:ngx_next/src/core/debug/debug.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

class Engine {}

class Car {
  final engine = inject<Engine>(Engine);
  final maybe = inject<String?>(_label, optional: true);
}

const _label = InjectionToken<String>('label');

void main() {
  tearDown(() => setInjectorProfiler(null));

  test('emits configure, create and inject events in order', () {
    final events = <String>[];
    setInjectorProfiler((e) {
      events.add(switch (e) {
        ProviderConfiguredEvent(:final providerRecord) => 'configured ${providerRecord.token}',
        InjectorToCreateInstanceEvent(:final token) => 'toCreate $token',
        InjectorCreatedInstanceEvent(:final instance) => 'created ${instance.runtimeType}',
        InjectedServiceEvent(:final service) =>
          'inject ${service.token} optional=${service.flags?.optional}',
        EffectCreatedEvent() => 'effect',
        AfterRenderEffectPhaseCreatedEvent() => 'after render effect phase',
      });
    });
    final injector = EnvironmentInjector([FactoryProvider(Engine, Engine.new), FactoryProvider(Car, Car.new)], Injector.nullInjector);
    injector.get<Car>(Car);
    expect(events, containsAllInOrder(['configured Engine', 'configured Car', 'toCreate Car', 'toCreate Engine',
        'created Engine', 'created Car']));
    expect(events.where((e) => e.startsWith('inject Engine')), hasLength(1));
  });

  test('framework DI debug data records providers and dependencies', () {
    setupFrameworkInjectorProfiler();
    final injector = EnvironmentInjector([FactoryProvider(Engine, Engine.new), FactoryProvider(Car, Car.new)], Injector.nullInjector);
    final car = injector.get<Car>(Car);
    expect(getInjectorProviders(injector).map((r) => r.token), containsAll([Engine, Car]));
    final deps = getDependenciesFromInjectable(injector, Car)!;
    expect(deps.instance, same(car));
    expect(deps.dependencies.map((d) => d.token), [Engine, _label]);
    expect(deps.dependencies.first.providedIn, same(injector));
    expect(deps.dependencies.first.value, same(car.engine));
    expect(deps.dependencies.last.flags!.optional, isTrue);
    teardownFrameworkInjectorProfiler();
  });

  test('effects are attributed to the injector that created them', () {
    setupFrameworkInjectorProfiler();
    final injector = EnvironmentInjector(const [], Injector.nullInjector, scopes: const {'root'});
    final ref = runInInjectionContext(injector, () => effect((_) {}));
    final graph = getSignalGraph(injector);
    expect(graph.nodes.map((n) => n.kind.name), contains('effect'));
    ref.destroy();
    teardownFrameworkInjectorProfiler();
  });
}
