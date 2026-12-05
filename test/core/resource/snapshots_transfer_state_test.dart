// Ports of angular/packages/core/test/resource/resource_snapshot_spec.ts
// (`resourceFromSnapshots`) and of the TransferState groups of
// resource_spec.ts (`resource(id: ...)`).
import 'package:ngx_next/core.dart';
import 'package:test/test.dart';

/// Runs the scheduled effects and settles the loaders.
Future<void> settle() async {
  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

EnvironmentInjector createInjector(List<Object> providers, {String platformId = 'browser'}) => EnvironmentInjector(
      [ValueProvider(PLATFORM_ID, platformId), ...providers],
      Injector.nullInjector,
      scopes: {'root'},
    );

void main() {
  group('resourceFromSnapshots', () {
    test('represents all stages of a resource', () {
      final source = signal<ResourceSnapshot<String>>(const ResourceValueSnapshot(ResourceStatus.idle, ''));
      final res = resourceFromSnapshots<String>(source);
      expect(res.status(), ResourceStatus.idle);
      expect(res.value(), '');
      expect(res.isLoading(), isFalse);
      expect(res.hasValue(), isTrue);

      for (final (status, value, loading) in [
        (ResourceStatus.loading, 'alpha', true),
        (ResourceStatus.resolved, 'beta', false),
        (ResourceStatus.reloading, 'gamma', true),
        (ResourceStatus.local, 'delta', false),
      ]) {
        source.set(ResourceValueSnapshot(status, value));
        expect(res.status(), status);
        expect(res.value(), value);
        expect(res.isLoading(), loading);
        expect(res.hasValue(), isTrue);
      }

      final error = StateError('x');
      source.set(ResourceErrorSnapshot<String>(error));
      expect(res.status(), ResourceStatus.error);
      expect(res.error(), same(error));
      expect(res.isLoading(), isFalse);
      expect(res.hasValue(), isFalse);
      expect(() => res.value(), throwsA(isA<ResourceValueError>().having((e) => e.cause, 'cause', same(error))));
    });

    test('hasValue() is false when the value is null', () {
      final res = resourceFromSnapshots<String?>(
          signal<ResourceSnapshot<String?>>(const ResourceValueSnapshot(ResourceStatus.loading, null)));
      expect(res.hasValue(), isFalse);
    });

    test('memoizes a snapshot function', () {
      var reads = 0;
      ResourceSnapshot<String> source() {
        reads++;
        return const ResourceValueSnapshot(ResourceStatus.resolved, 'test');
      }

      final res = resourceFromSnapshots<String>(source);
      res.status();
      res.value();
      res.error();
      expect(reads, 1);
    });

    test('rejects other sources', () {
      expect(() => resourceFromSnapshots<String>('nope'), throwsArgumentError);
    });
  });

  group('resource(id:) with TransferState', () {
    late EnvironmentInjector injector;
    late TransferState transferState;

    setUp(() {
      injector = createInjector([
        FactoryProvider(TransferState, TransferState.new),
        FactoryProvider(
            CACHE_ACTIVE,
            () => CacheState(
                isActive: true,
                getTransferState: (injector) => injector.get<TransferState>(TransferState))),
      ]);
      transferState = injector.get<TransferState>(TransferState);
    });
    tearDown(() => injector.destroy());

    test('reads from TransferState when the key is present', () async {
      transferState.set(makeStateKey<int>('test-key'), 123);
      var loads = 0;
      final res = resource<int?, Object?>(
          loader: (_) async {
            loads++;
            return 456;
          },
          id: 'test-key',
          injector: injector);
      // Synchronously resolved from the cache.
      expect(res.status(), ResourceStatus.resolved);
      expect(res.value(), 123);
      // The loader does not run.
      await settle();
      expect(res.value(), 123);
      expect(loads, 0);
    });

    test('writes to TransferState on the server once resolved', () async {
      injector.destroy();
      injector = createInjector([FactoryProvider(TransferState, TransferState.new)], platformId: 'server');
      transferState = injector.get<TransferState>(TransferState);
      final res = resource<int?, Object?>(loader: (_) async => 789, id: 'server-key', injector: injector);
      expect(res.status(), ResourceStatus.loading);
      await settle();
      expect(res.status(), ResourceStatus.resolved);
      expect(res.value(), 789);
      expect(transferState.get<int?>(makeStateKey<int?>('server-key'), null), 789);
    });

    test('does not write errors to TransferState on the server', () async {
      injector.destroy();
      injector = createInjector([FactoryProvider(TransferState, TransferState.new)], platformId: 'server');
      transferState = injector.get<TransferState>(TransferState);
      final res =
          resource<int?, Object?>(loader: (_) async => throw StateError('x'), id: 'error-key', injector: injector);
      await settle();
      expect(res.status(), ResourceStatus.error);
      expect(transferState.hasKey(makeStateKey<int?>('error-key')), isFalse);
    });

    test('does not write to TransferState on the client', () async {
      final res = resource<int?, Object?>(loader: (_) async => 101112, id: 'client-key', injector: injector);
      await settle();
      expect(res.status(), ResourceStatus.resolved);
      expect(res.value(), 101112);
      expect(transferState.hasKey(makeStateKey<int?>('client-key')), isFalse);
    });

    test('does not read from TransferState once the cache is inactive', () async {
      transferState.set(makeStateKey<int>('test-key'), 123);
      injector.get<CacheState>(CACHE_ACTIVE).isActive = false;
      final res = resource<int?, Object?>(loader: (_) async => 456, id: 'test-key', injector: injector);
      expect(res.status(), ResourceStatus.loading);
      await settle();
      expect(res.value(), 456);
    });
  });

  test('without hydration, TransferState is not read on the client', () async {
    final injector = createInjector([
      FactoryProvider(TransferState, TransferState.new),
      FactoryProvider(CACHE_ACTIVE, () => CacheState(isActive: true)),
    ]);
    addTearDown(injector.destroy);
    injector.get<TransferState>(TransferState).set(makeStateKey<int>('test-key'), 123);
    final res = resource<int?, Object?>(loader: (_) async => 456, id: 'test-key', injector: injector);
    expect(res.status(), ResourceStatus.loading);
    await settle();
    expect(res.value(), 456);
  });
}
