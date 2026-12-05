// Port of angular/packages/core/src/change_detection/differs/iterable_differs.ts.
import '../../core/di/injector.dart';
import '../../core/view/list_reconciliation.dart' show TrackByFunction;
import '../errors.dart';
import '../util/js.dart';
import '../util/root_injectables.dart';
import 'default_iterable_differ.dart';

export '../../core/view/list_reconciliation.dart' show TrackByFunction;

/// A type describing supported iterable types (Angular's `NgIterable`).
typedef NgIterable<T> = Iterable<T>;

/// A strategy for tracking changes over time to an iterable. Used by
/// `NgForOf` to respond to changes in an iterable by effecting equivalent
/// changes in the DOM.
abstract interface class IterableDiffer<V> {
  /// Compute a difference between the previous state and the new [object]
  /// state. Returns null if no changes, otherwise an object describing them.
  IterableChanges<V>? diff(Iterable<V>? object);
}

/// An object describing the changes in the `Iterable` collection since last
/// time `IterableDiffer.diff()` was invoked.
abstract interface class IterableChanges<V> {
  /// Iterate over all changes. `IterableChangeRecord` will contain
  /// information about changes to each item.
  void forEachItem(void Function(IterableChangeRecord<V> record) fn);

  /// Iterate over a set of operations which when applied to the original
  /// `Iterable` will produce the new `Iterable`.
  ///
  /// NOTE: These are not necessarily the actual operations which were applied
  /// to the original `Iterable`, rather these are a set of computed
  /// operations which may not be the same as the ones applied.
  void forEachOperation(
      void Function(IterableChangeRecord<V> record, int? previousIndex, int? currentIndex) fn);

  /// Iterate over changes in the order of original `Iterable` showing where
  /// the original items have moved.
  void forEachPreviousItem(void Function(IterableChangeRecord<V> record) fn);

  /// Iterate over all added items.
  void forEachAddedItem(void Function(IterableChangeRecord<V> record) fn);

  /// Iterate over all moved items.
  void forEachMovedItem(void Function(IterableChangeRecord<V> record) fn);

  /// Iterate over all removed items.
  void forEachRemovedItem(void Function(IterableChangeRecord<V> record) fn);

  /// Iterate over all items which had their identity (as computed by the
  /// `TrackByFunction`) changed.
  void forEachIdentityChange(void Function(IterableChangeRecord<V> record) fn);
}

/// Record representing the item change information.
abstract interface class IterableChangeRecord<V> {
  /// Current index of the item in `Iterable` or null if removed.
  int? get currentIndex;

  /// Previous index of the item in `Iterable` or null if added.
  int? get previousIndex;

  /// The item.
  V get item;

  /// Track by identity as computed by the `TrackByFunction`.
  Object? get trackById;
}

/// Provides a factory for [IterableDiffer].
abstract interface class IterableDifferFactory {
  bool supports(Object? objects);
  IterableDiffer<V> create<V>([TrackByFunction<V>? trackByFn]);
}

IterableDiffers defaultIterableDiffersFactory() => IterableDiffers(<IterableDifferFactory>[DefaultIterableDifferFactory()]);

/// A repository of different iterable diffing strategies used by NgFor,
/// NgClass, and others.
class IterableDiffers {
  IterableDiffers(this.factories);

  /// Root injectable definition (Angular's `ɵprov`, `providedIn: 'root'`).
  static const InjectableDef<IterableDiffers> provider =
      InjectableDef<IterableDiffers>(token: IterableDiffers, factory: defaultIterableDiffersFactory);

  final List<IterableDifferFactory> factories;

  static IterableDiffers create(List<IterableDifferFactory> factories, [IterableDiffers? parent]) {
    if (parent != null) {
      final copied = parent.factories.toList();
      factories = [...factories, ...copied];
    }
    return IterableDiffers(factories);
  }

  /// Takes an array of [IterableDifferFactory] and returns a provider used
  /// to extend the inherited [IterableDiffers] instance with the provided
  /// factories and return a new [IterableDiffers] instance.
  ///
  /// The following example shows how to extend an existing list of factories,
  /// which will only be applied to the injector for this component and its
  /// children. This step is all that's required to make a new [IterableDiffer]
  /// available.
  ///
  /// ```dart
  /// @Component(viewProviders: [IterableDiffers.extend([ImmutableListDiffer()])])
  /// ```
  static Provider extend(List<IterableDifferFactory> factories) {
    return FactoryProvider(IterableDiffers, () {
      final parent = injectProvidedInRoot<IterableDiffers?>(provider, optional: true, skipSelf: true);
      // if parent is null, it means that we are in the root injector and we
      // have just overridden the default injection mechanism for
      // IterableDiffers, in such a case just assume
      // `defaultIterableDiffersFactory`.
      return IterableDiffers.create(factories, parent ?? defaultIterableDiffersFactory());
    });
  }

  IterableDifferFactory find(Object? iterable) {
    for (final f in factories) {
      if (f.supports(iterable)) return f;
    }
    throw RuntimeError(
      RuntimeErrorCode.noSupportingDifferFactory,
      "Cannot find a differ supporting object '${stringify(iterable)}' of type '${getTypeNameForDebugging(iterable)}'",
    );
  }
}

/// Injects the [IterableDiffers] of the current injection context.
IterableDiffers injectIterableDiffers() => injectProvidedInRoot(IterableDiffers.provider);

String getTypeNameForDebugging(Object? type) => type is Type ? type.toString() : jsTypeOf(type);
