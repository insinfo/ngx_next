// Port of angular/packages/core/src/change_detection/differs/keyvalue_differs.ts.
import '../../core/di/injector.dart';
import '../errors.dart';
import '../util/js.dart';
import '../util/root_injectables.dart';
import 'default_keyvalue_differ.dart';

/// A differ that tracks changes made to an object over time.
abstract interface class KeyValueDiffer<K, V> {
  /// Compute a difference between the previous state and the new [object]
  /// state. Returns null if no changes, otherwise an object describing them.
  KeyValueChanges<K, V>? diff(Map<K, V>? object);
}

/// An object describing the changes in the `Map` or `{[k:string]: string}`
/// since last time `KeyValueDiffer.diff()` was invoked.
abstract interface class KeyValueChanges<K, V> {
  /// Iterate over all changes. `KeyValueChangeRecord` will contain
  /// information about changes to each item.
  void forEachItem(void Function(KeyValueChangeRecord<K, V> r) fn);

  /// Iterate over changes in the order of original Map showing where the
  /// original items have moved.
  void forEachPreviousItem(void Function(KeyValueChangeRecord<K, V> r) fn);

  /// Iterate over all keys for which values have changed.
  void forEachChangedItem(void Function(KeyValueChangeRecord<K, V> r) fn);

  /// Iterate over all added items.
  void forEachAddedItem(void Function(KeyValueChangeRecord<K, V> r) fn);

  /// Iterate over all removed items.
  void forEachRemovedItem(void Function(KeyValueChangeRecord<K, V> r) fn);
}

/// Record representing the item change information.
abstract interface class KeyValueChangeRecord<K, V> {
  /// Current key in the Map.
  K get key;

  /// Current value for the key or `null` if removed.
  V? get currentValue;

  /// Previous value for the key or `null` if added.
  V? get previousValue;
}

/// Provides a factory for [KeyValueDiffer].
abstract interface class KeyValueDifferFactory {
  /// Test to see if the differ knows how to diff this kind of object.
  bool supports(Object? objects);

  /// Create a `KeyValueDiffer`.
  KeyValueDiffer<K, V> create<K, V>();
}

KeyValueDiffers defaultKeyValueDiffersFactory() =>
    KeyValueDiffers(<KeyValueDifferFactory>[const DefaultKeyValueDifferFactory()]);

/// A repository of different Map diffing strategies used by NgClass, NgStyle,
/// and others.
class KeyValueDiffers {
  KeyValueDiffers(this.factories);

  /// Root injectable definition (Angular's `ɵprov`, `providedIn: 'root'`).
  static const InjectableDef<KeyValueDiffers> provider =
      InjectableDef<KeyValueDiffers>(token: KeyValueDiffers, factory: defaultKeyValueDiffersFactory);

  final List<KeyValueDifferFactory> factories;

  static KeyValueDiffers create(List<KeyValueDifferFactory> factories, [KeyValueDiffers? parent]) {
    if (parent != null) {
      final copied = parent.factories.toList();
      factories = [...factories, ...copied];
    }
    return KeyValueDiffers(factories);
  }

  /// Takes an array of [KeyValueDifferFactory] and returns a provider used to
  /// extend the inherited [KeyValueDiffers] instance with the provided
  /// factories and return a new [KeyValueDiffers] instance.
  static Provider extend(List<KeyValueDifferFactory> factories) {
    return FactoryProvider(KeyValueDiffers, () {
      final parent = injectProvidedInRoot<KeyValueDiffers?>(provider, optional: true, skipSelf: true);
      // if parent is null, it means that we are in the root injector and we
      // have just overridden the default injection mechanism for
      // KeyValueDiffers, in such a case just assume
      // `defaultKeyValueDiffersFactory`.
      return KeyValueDiffers.create(factories, parent ?? defaultKeyValueDiffersFactory());
    });
  }

  KeyValueDifferFactory find(Object? kv) {
    for (final f in factories) {
      if (f.supports(kv)) return f;
    }
    throw RuntimeError(RuntimeErrorCode.noSupportingDifferFactory,
        "Cannot find a differ supporting object '${stringify(kv)}'");
  }
}

/// Injects the [KeyValueDiffers] of the current injection context.
KeyValueDiffers injectKeyValueDiffers() => injectProvidedInRoot(KeyValueDiffers.provider);
