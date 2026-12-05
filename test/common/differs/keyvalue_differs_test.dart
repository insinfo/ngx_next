// Port of angular/packages/core/test/change_detection/differs/keyvalue_differs_spec.ts.
//
// `TestBed` with a root `NgModule` becomes a root-scoped [EnvironmentInjector]
// holding the module's providers.
import 'package:ngx_next/src/common/differs/keyvalue_differs.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:test/test.dart';

class _FakeKeyValueDiffer<K, V> implements KeyValueDiffer<K, V> {
  @override
  KeyValueChanges<K, V>? diff(Map<K, V>? object) => null;
}

class MyKeyValueDifferFactory implements KeyValueDifferFactory {
  MyKeyValueDifferFactory(this.log, this.differ);

  final List<Object?> log;
  final KeyValueDiffer<Object?, Object?> differ;

  @override
  bool supports(Object? objects) {
    log
      ..add('supports')
      ..add(objects);
    return true;
  }

  @override
  KeyValueDiffer<K, V> create<K, V>() {
    log.add('create');
    return differ as KeyValueDiffer<K, V>;
  }
}

void main() {
  group('KeyValueDiffers', () {
    test('should support .extend in root NgModule', () {
      final KeyValueDiffer<Object?, Object?> differ = _FakeKeyValueDiffer<Object?, Object?>();
      final log = <Object?>[];

      // TestBed.configureTestingModule({imports: [MyModule]}) with
      // MyModule.providers = [KeyValueDiffers.extend([...])].
      final root = EnvironmentInjector(
        [
          KeyValueDiffers.extend([MyKeyValueDifferFactory(log, differ)]),
        ],
        Injector.nullInjector,
        scopes: const {'root'},
      );
      final differs = root.get<KeyValueDiffers>(KeyValueDiffers);
      final created = differs.find('VALUE').create<Object?, Object?>();
      expect(created, same(differ));
      expect(log, ['supports', 'VALUE', 'create']);
    });
  });
}
