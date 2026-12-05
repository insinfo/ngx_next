// Port of angular/packages/forms/signals/test/node/api/metadata.spec.ts.
// The two `Injector.create` spy specs are covered structurally: field
// injectors are created lazily by `FieldNodeStructure.injector`.
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

void main() {
  group('metadata', () {
    test('plain metadata and built-in rules', () {
      final key = createMetadataKey<String>();
      final model = signal<M>({'name': '', 'quantity': 0, 'label': 'initial'});
      final f = form(model, (p) {
        required(p['name']);
        debounce(p['name'], 0);
        min(p.child<num?>('quantity'), 1);
        metadata(p.child<String>('label'), key, (ctx) => ctx.value());
      }, opts());
      expect(f['name']().invalid(), true);
      expect(f['quantity']().invalid(), true);
      expect(f['label']().metadata(key)!(), 'initial');
      model.set({'name': 'updated', 'quantity': 1, 'label': 'updated'});
      expect(f['name']().valid(), true);
      expect(f['quantity']().valid(), true);
      expect(f['label']().metadata(key)!(), 'updated');
    });

    test('should share a field injector between managed keys and clean them up on removal', () async {
      const token = InjectionToken<String>('metadata dependency');
      final injector = Injector.create(providers: [const ValueProvider(token, 'provided')]);
      final contexts = <Injector>[];
      final created = <String>[];
      final destroyed = <String>[];
      MetadataKey<Signal<String?>, String, String?> makeKey(String name) =>
          createManagedMetadataKey<Signal<String?>, String>((state, params) {
            expect(inject<String>(token), 'provided');
            contexts.add(inject<Injector>(Injector));
            created.add(name);
            inject<DestroyRef>(DestroyRef).onDestroy(() => destroyed.add(name));
            return params;
          });
      final first = makeKey('first');
      final second = makeKey('second');
      final model = signal<List<M>>([
        {'value': 'a'},
        {'value': 'b'},
      ]);
      final f = form(model, (p) {
        applyEach<M>(p, (item) {
          required(item['value']);
          metadata(item.child<String>('value'), first, (ctx) => ctx.value());
          metadata(item.child<String>('value'), second, (ctx) => ctx.value());
        });
      }, opts(injector: injector));
      f[0]['value']();
      f[1]['value']();
      expect(created, ['first', 'second', 'first', 'second']);
      expect(identical(contexts[0], contexts[1]), isTrue);
      expect(identical(contexts[2], contexts[3]), isTrue);
      expect(identical(contexts[0], contexts[2]), isFalse);
      expect(identical(contexts[0], injector), isFalse);
      expect(f[0]['value']().metadata(first)!(), 'a');
      expect(f[0]['value']().metadata(second)!(), 'a');
      await whenStable();
      model.set([model()[1]]);
      await whenStable();
      expect(destroyed, ['first', 'second']);
      expect(f[0]['value']().metadata(first)!(), 'b');
      model.set([]);
      await whenStable();
      expect(destroyed, ['first', 'second', 'first', 'second']);
      expect(created.length, 4);
    });

    FieldTree<M> xy(void Function(SchemaPath<M> p) s) => form(signal<M>({'x': 0, 'y': 0}), s, opts());

    test('should reduce values with MetadataReducer.and', () {
      final key = createReducedMetadataKey<bool, bool>(MetadataReducer.and());
      final f = xy((p) {
        metadata(p['x'], key, (_) => true);
        metadata(p['y'], key, (_) => true);
        metadata(p['y'], key, (_) => false);
        metadata(p['y'], key, (_) => true);
      });
      expect(f().metadata(key), isNull);
      expect(f['x']().metadata(key)?.call(), true);
      expect(f['y']().metadata(key)?.call(), false);
    });

    test('should reduce values with MetadataReducer.or', () {
      final key = createReducedMetadataKey<bool, bool>(MetadataReducer.or());
      final f = xy((p) {
        metadata(p['x'], key, (_) => false);
        metadata(p['y'], key, (_) => false);
        metadata(p['y'], key, (_) => true);
        metadata(p['y'], key, (_) => false);
      });
      expect(f().metadata(key), isNull);
      expect(f['x']().metadata(key)?.call(), false);
      expect(f['y']().metadata(key)?.call(), true);
    });

    test('should reduce values with MetadataReducer.list', () {
      final key = createReducedMetadataKey<String?, List<String>>(MetadataReducer.list<String>());
      final f = xy((p) {
        metadata(p['x'], key, (_) => 'a');
        metadata(p['y'], key, (_) => 'b');
        metadata(p['y'], key, (_) => 'c');
      });
      expect(f().metadata(key), isNull);
      expect(f['x']().metadata(key)?.call(), ['a']);
      expect(f['y']().metadata(key)?.call(), ['b', 'c']);
    });

    test('should reduce values with MetadataReducer.max', () {
      final key = createReducedMetadataKey<num?, num?>(MetadataReducer.max<num>());
      final f = xy((p) {
        metadata(p['x'], key, (_) => 10);
        metadata(p['y'], key, (_) => 10);
        metadata(p['y'], key, (_) => 50);
        metadata(p['y'], key, (_) => 20);
      });
      expect(f().metadata(key), isNull);
      expect(f['x']().metadata(key)?.call(), 10);
      expect(f['y']().metadata(key)?.call(), 50);
    });

    test('should reduce values with MetadataReducer.min', () {
      final key = createReducedMetadataKey<num?, num?>(MetadataReducer.min<num>());
      final f = xy((p) {
        metadata(p['x'], key, (_) => 10);
        metadata(p['y'], key, (_) => 10);
        metadata(p['y'], key, (_) => 5);
        metadata(p['y'], key, (_) => 20);
      });
      expect(f['x']().metadata(key)?.call(), 10);
      expect(f['y']().metadata(key)?.call(), 5);
    });

    test('should reduce values with MetadataReducer.override', () {
      final key = createReducedMetadataKey<int, int?>(MetadataReducer.override<int>());
      final f = xy((p) {
        metadata(p['x'], key, (_) => 10);
        metadata(p['y'], key, (_) => 10);
        metadata(p['y'], key, (_) => 5);
        metadata(p['y'], key, (_) => 20);
      });
      expect(f['x']().metadata(key)?.call(), 10);
      expect(f['y']().metadata(key)?.call(), 20);
    });

    test('hasMetadata', () {
      final key = createMetadataKey<String>();
      final f = xy((p) => metadata(p['x'], key, (_) => 'v'));
      expect(f['x']().hasMetadata(key), true);
      expect(f['y']().hasMetadata(key), false);
      expect(f['y']().metadata(key), isNull);
    });
  });
}
