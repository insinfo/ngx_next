// Port of angular/packages/forms/signals/src/api/rules/metadata.ts.
// ignore_for_file: non_constant_identifier_names
import '../../../../core/signals/signals.dart';
import '../../field/resolution.dart';
import '../../schema/logic.dart';
import '../../schema/path_node.dart';
import '../../schema/schema.dart';
import '../types.dart';

/// Adds metadata [logic] for [key] to [path] and returns [key].
MetadataKey<R, W, A> metadata<T, R, W, A>(
  SchemaPath<T> path,
  MetadataKey<R, W, A> key,
  W Function(FieldContext<T> ctx) logic,
) {
  assertPathIsCurrent(path);
  final pathNode = FieldPathNode.unwrapFieldPath(path);
  pathNode.builder.addMetadataRule(key, logic as RawLogicFn);
  return key;
}

/// Combines metadata values contributed by several rules.
abstract class MetadataReducer<TAcc, TItem> {
  const MetadataReducer();

  /// A reducer from functions.
  const factory MetadataReducer.custom({
    required TAcc Function(TAcc acc, TItem item) reduce,
    required TAcc Function() getInitial,
  }) = _CustomReducer<TAcc, TItem>;

  TAcc reduce(TAcc acc, TItem item);
  TAcc getInitial();

  /// Collects the non-null items into a list.
  static MetadataReducer<List<T>, T?> list<T>() => _ListReducer<T>();

  /// Keeps the smallest item (`num` or `DateTime`).
  static MetadataReducer<T?, T?> min<T extends Object>() => _MinMaxReducer<T>(true);

  /// Keeps the largest item (`num` or `DateTime`).
  static MetadataReducer<T?, T?> max<T extends Object>() => _MinMaxReducer<T>(false);

  /// Logical OR (initial: false).
  static MetadataReducer<bool, bool> or() => const _OrReducer();

  /// Logical AND (initial: true).
  static MetadataReducer<bool, bool> and() => const _AndReducer();

  /// The last item wins (initial: null).
  static MetadataReducer<T?, T> override<T>() => _OverrideReducer<T>(null);

  /// The last item wins (initial: [getInitial]).
  static MetadataReducer<T, T> overrideWith<T>(T Function() getInitial) =>
      _CustomReducer<T, T>(reduce: _last, getInitial: getInitial);

  static T _last<T>(T _, T item) => item;
}

class _CustomReducer<A, I> extends MetadataReducer<A, I> {
  const _CustomReducer({required A Function(A acc, I item) reduce, required A Function() getInitial})
      : _reduce = reduce,
        _getInitial = getInitial;
  final A Function(A acc, I item) _reduce;
  final A Function() _getInitial;
  @override
  A reduce(A acc, I item) => _reduce(acc, item);
  @override
  A getInitial() => _getInitial();
}

class _ListReducer<T> extends MetadataReducer<List<T>, T?> {
  const _ListReducer();
  @override
  List<T> reduce(List<T> acc, T? item) => item == null ? acc : [...acc, item];
  @override
  List<T> getInitial() => <T>[];
}

class _MinMaxReducer<T extends Object> extends MetadataReducer<T?, T?> {
  const _MinMaxReducer(this._min);
  final bool _min;
  @override
  T? reduce(T? acc, T? item) {
    if (acc == null || item == null) return acc ?? item;
    final c = (item as Comparable<Object?>).compareTo(acc);
    return _min ? (c < 0 ? item : acc) : (c > 0 ? item : acc);
  }

  @override
  T? getInitial() => null;
}

class _OrReducer extends MetadataReducer<bool, bool> {
  const _OrReducer();
  @override
  bool reduce(bool acc, bool item) => acc || item;
  @override
  bool getInitial() => false;
}

class _AndReducer extends MetadataReducer<bool, bool> {
  const _AndReducer();
  @override
  bool reduce(bool acc, bool item) => acc && item;
  @override
  bool getInitial() => true;
}

class _OverrideReducer<T> extends MetadataReducer<T?, T> {
  const _OverrideReducer(this._initial);
  final T? _initial;
  @override
  T? reduce(T? acc, T item) => item;
  @override
  T? getInitial() => _initial;
}

/// Identifies a piece of metadata attached to fields by schema rules.
///
/// [TRead] is what `FieldState.metadata(key)` returns, [TWrite] what rules
/// contribute and [TAcc] the reduced value.
class MetadataKey<TRead, TWrite, TAcc> {
  MetadataKey._(this.reducer, this._create);

  final MetadataReducer<TAcc, TWrite> reducer;
  final TRead Function(FieldState<Object?> state, Signal<TAcc> data)? _create;

  /// Marks keys whose value is an async validation resource (reloaded by
  /// `FieldState.reloadValidation`).
  bool isAsyncValidationResource = false;

  /// Whether the key is managed (has a `create` function).
  bool get isManaged => _create != null;

  /// Internal: creates the merge logic with this key's types.
  MetadataMergeLogic<TAcc> createMergeLogic(List<BoundPredicate> predicates) =>
      MetadataMergeLogic<TAcc>(predicates, this);

  /// Internal: the value of a non-managed key.
  Signal<TAcc> createSignal(Object? Function() compute) => computed<TAcc>(() => compute() as TAcc);

  /// Internal: runs the `create` function of a managed key.
  TRead runCreate(FieldState<Object?> state, Object? Function() compute) =>
      _create!(state, computed<TAcc>(() => compute() as TAcc));
}

/// A key whose value is a limit (`min`, `max`, `minLength`, ...).
typedef LimitKey<T> = MetadataKey<Signal<T?>, T?, T?>;

/// A key whose value selects another [LimitKey] (`MIN`/`MAX` select the
/// number or date key).
typedef LimitSelectionKey = MetadataKey<Signal<LimitKey<Object>?>, LimitKey<Object>?, LimitKey<Object>?>;

/// Creates a metadata key whose last contributed value wins.
MetadataKey<Signal<W?>, W, W?> createMetadataKey<W>() =>
    MetadataKey<Signal<W?>, W, W?>._(MetadataReducer.override<W>(), null);

/// Creates a metadata key reduced with [reducer].
MetadataKey<Signal<A>, W, A> createReducedMetadataKey<W, A>(MetadataReducer<A, W> reducer) =>
    MetadataKey<Signal<A>, W, A>._(reducer, null);

/// Creates a managed metadata key: [create] runs once per field, in the
/// field's injection context, with a signal of the reduced value.
MetadataKey<R, W, W?> createManagedMetadataKey<R, W>(R Function(FieldState<Object?> state, Signal<W?> data) create) =>
    MetadataKey<R, W, W?>._(MetadataReducer.override<W>(), create);

/// Creates a managed metadata key reduced with [reducer].
MetadataKey<R, W, A> createManagedReducedMetadataKey<R, W, A>(
  R Function(FieldState<Object?> state, Signal<A> data) create,
  MetadataReducer<A, W> reducer,
) =>
    MetadataKey<R, W, A>._(reducer, create);

LimitSelectionKey createLimitSelectionKey() => createMetadataKey<LimitKey<Object>>();

/// Whether the field is required.
final MetadataKey<Signal<bool>, bool, bool> REQUIRED = createReducedMetadataKey(MetadataReducer.or());

/// Selects the key holding the minimum (number or date).
final LimitSelectionKey MIN = createLimitSelectionKey();
final LimitKey<DateTime> MIN_DATE = createReducedMetadataKey<DateTime?, DateTime?>(MetadataReducer.max<DateTime>());
final LimitKey<num> MIN_NUMBER = createReducedMetadataKey<num?, num?>(MetadataReducer.max<num>());

/// Selects the key holding the maximum (number or date).
final LimitSelectionKey MAX = createLimitSelectionKey();
final LimitKey<DateTime> MAX_DATE = createReducedMetadataKey<DateTime?, DateTime?>(MetadataReducer.min<DateTime>());
final LimitKey<num> MAX_NUMBER = createReducedMetadataKey<num?, num?>(MetadataReducer.min<num>());

final LimitKey<int> MIN_LENGTH = createReducedMetadataKey<int?, int?>(MetadataReducer.max<int>());
final LimitKey<int> MAX_LENGTH = createReducedMetadataKey<int?, int?>(MetadataReducer.min<int>());

/// The patterns a field must match.
final MetadataKey<Signal<List<RegExp>>, RegExp?, List<RegExp>> PATTERN =
    createReducedMetadataKey(MetadataReducer.list<RegExp>());
