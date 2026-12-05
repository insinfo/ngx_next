// Port of angular/packages/core/test/change_detection/differs/iterable_differs_spec.ts.
//
// Jasmine spy factories become [_SpyIterableDifferFactory] (configurable
// `supports` result). `TestBed` with a root `NgModule` becomes a root-scoped
// [EnvironmentInjector] holding the module's providers.
import 'package:ngx_next/src/common/differs/iterable_differs.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:test/test.dart';

/// `jasmine.createSpyObj('IterableDifferFactory', ['supports'])`.
class _SpyIterableDifferFactory implements IterableDifferFactory {
  /// `supports.and.returnValue(...)`; an unconfigured spy returns undefined.
  bool returnValue = false;

  @override
  bool supports(Object? objects) => returnValue;

  @override
  IterableDiffer<V> create<V>([TrackByFunction<V>? trackByFn]) => throw UnimplementedError('spy');
}

class _FakeIterableDiffer<V> implements IterableDiffer<V> {
  @override
  IterableChanges<V>? diff(Iterable<V>? object) => null;
}

class MyIterableDifferFactory implements IterableDifferFactory {
  MyIterableDifferFactory(this.log, this.differ);

  final List<Object?> log;
  final IterableDiffer<Object?> differ;

  @override
  bool supports(Object? objects) {
    log
      ..add('supports')
      ..add(objects);
    return true;
  }

  @override
  IterableDiffer<V> create<V>([TrackByFunction<V>? trackByFn]) {
    log.add('create');
    return differ as IterableDiffer<V>;
  }
}

void main() {
  group('IterableDiffers', () {
    late _SpyIterableDifferFactory factory1;
    late _SpyIterableDifferFactory factory2;
    late _SpyIterableDifferFactory factory3;

    setUp(() {
      factory1 = _SpyIterableDifferFactory();
      factory2 = _SpyIterableDifferFactory();
      factory3 = _SpyIterableDifferFactory();
    });

    test('should throw when no suitable implementation found', () {
      final differs = IterableDiffers(<IterableDifferFactory>[]);
      expect(
        () => differs.find('some object'),
        throwsA(predicate((Object? e) => e.toString().contains("Cannot find a differ supporting object 'some object'"))),
      );
    });

    test('should return the first suitable implementation', () {
      factory1.returnValue = false;
      factory2.returnValue = true;
      factory3.returnValue = true;

      final differs = IterableDiffers.create([factory1, factory2, factory3]);
      expect(differs.find('some object'), same(factory2));
    });

    test('should copy over differs from the parent repo', () {
      factory1.returnValue = true;
      factory2.returnValue = false;

      final parent = IterableDiffers.create([factory1]);
      final child = IterableDiffers.create([factory2], parent);

      expect(child.factories, [factory2, factory1]);
    });

    group('.extend()', () {
      test('should extend di-inherited differs', () {
        final differ = IterableDiffers([factory1]);
        final injector = Injector.create(providers: [ValueProvider(IterableDiffers, differ)]);
        final childInjector = Injector.create(
          providers: [IterableDiffers.extend([factory2])],
          parent: injector,
        );

        expect(injector.get<IterableDiffers>(IterableDiffers).factories, [factory1]);

        expect(childInjector.get<IterableDiffers>(IterableDiffers).factories, [factory2, factory1]);
      });

      test('should support .extend in root NgModule', () {
        final IterableDiffer<Object?> differ = _FakeIterableDiffer<Object?>();
        final log = <Object?>[];

        // TestBed.configureTestingModule({imports: [MyModule]}) with
        // MyModule.providers = [IterableDiffers.extend([...])].
        final root = EnvironmentInjector(
          [
            IterableDiffers.extend([MyIterableDifferFactory(log, differ)]),
          ],
          Injector.nullInjector,
          scopes: const {'root'},
        );
        final differs = root.get<IterableDiffers>(IterableDiffers);
        final created = differs.find('VALUE').create<Object?>();
        expect(created, same(differ));
        expect(log, ['supports', 'VALUE', 'create']);
      });
    });
  });
}
