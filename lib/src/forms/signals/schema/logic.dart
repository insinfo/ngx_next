// Port of angular/packages/forms/signals/src/schema/logic.ts.
import '../../../core/signals/signals.dart';
import '../api/rules/metadata.dart';
import '../api/rules/validation/validation_errors.dart';
import '../api/types.dart';
import '../field/context.dart';
import '../field/node.dart';
import '../field/resolution.dart';

/// Key of the dynamic child of an array path (`applyEach`), Angular's
/// `DYNAMIC` symbol.
const Object dynamicKey = _Marker('DYNAMIC');

/// Returned by a logic function whose predicates do not hold.
const Object _ignored = _Marker('IGNORED');

/// Marks a pending async validation result (Angular's `'pending'`).
const Object pendingValidation = _Marker('pending');

class _Marker {
  const _Marker(this.name);
  final String name;
  @override
  String toString() => name;
}

/// A predicate guarding conditional logic (`applyWhen`).
class Predicate {
  const Predicate(this.fn, this.path);
  final RawLogicFn fn;
  final SchemaPath<Object?> path;
}

/// A [Predicate] bound to the depth of the logic node it guards.
class BoundPredicate extends Predicate {
  BoundPredicate(Predicate p, this.depth) : super(p.fn, p.path);
  final int depth;
}

/// Base of the logic accumulators of a field.
abstract class AbstractLogic<TReturn> {
  AbstractLogic(this._predicates);

  final List<BoundPredicate> _predicates;
  final List<RawLogicFn> fns = [];

  TReturn compute(FieldNodeContext arg);
  TReturn get defaultValue;

  /// Adds a logic function.
  void push(RawLogicFn logicFn) => fns.add(_wrapWithPredicates(_predicates, logicFn));

  /// Merges the functions of [other], wrapping them with this logic's
  /// predicates.
  void mergeIn(AbstractLogic<Object?> other) {
    if (_predicates.isEmpty) {
      fns.addAll(other.fns);
    } else {
      for (final fn in other.fns) {
        fns.add(_wrapWithPredicates(_predicates, fn));
      }
    }
  }

  bool hasRules() => fns.isNotEmpty;
}

/// Logical OR of boolean logic functions.
class BooleanOrLogic extends AbstractLogic<bool> {
  BooleanOrLogic(super.predicates);

  @override
  bool get defaultValue => false;

  @override
  bool compute(FieldNodeContext arg) {
    for (var i = 0; i < fns.length; i++) {
      final result = fns[i](arg);
      if (result == true) return true;
    }
    return false;
  }
}

/// Concatenates the (single or list) results of logic functions, skipping
/// ignored elements.
class ArrayMergeIgnoreLogic<E> extends AbstractLogic<List<E>> {
  ArrayMergeIgnoreLogic(super.predicates, this._ignore);

  /// Ignores `null` elements.
  static ArrayMergeIgnoreLogic<E> ignoreNull<E>(List<BoundPredicate> predicates) =>
      ArrayMergeIgnoreLogic<E>(predicates, _isNull);

  static bool _isNull(Object? e) => e == null;

  final bool Function(Object? e)? _ignore;

  @override
  List<E> get defaultValue => <E>[];

  @override
  List<E> compute(FieldNodeContext arg) {
    final out = <E>[];
    final ignore = _ignore;
    for (var i = 0; i < fns.length; i++) {
      final value = fns[i](arg);
      if (value == null || identical(value, _ignored)) continue;
      if (value is Iterable) {
        for (final e in value) {
          if (ignore != null && ignore(e)) continue;
          out.add(e as E);
        }
      } else {
        if (ignore != null && ignore(value)) continue;
        out.add(value as E);
      }
    }
    return out;
  }
}

/// [ArrayMergeIgnoreLogic] that ignores nothing.
class ArrayMergeLogic<E> extends ArrayMergeIgnoreLogic<E> {
  ArrayMergeLogic(List<BoundPredicate> predicates) : super(predicates, null);
}

/// Reduces metadata values with the reducer of a [MetadataKey].
class MetadataMergeLogic<TAcc> extends AbstractLogic<TAcc> {
  MetadataMergeLogic(super.predicates, this._key);

  final MetadataKey<Object?, Object?, TAcc> _key;

  @override
  TAcc get defaultValue => _key.reducer.getInitial();

  @override
  TAcc compute(FieldNodeContext ctx) {
    final reducer = _key.reducer;
    var acc = reducer.getInitial();
    for (var i = 0; i < fns.length; i++) {
      final item = fns[i](ctx);
      if (!identical(item, _ignored)) acc = reducer.reduce(acc, item);
    }
    return acc;
  }
}

RawLogicFn _wrapWithPredicates(List<BoundPredicate> predicates, RawLogicFn logicFn) {
  if (predicates.isEmpty) return logicFn;
  return (FieldNodeContext arg) {
    for (final predicate in predicates) {
      var predicateField = arg.stateOfNode(predicate.path);
      final depthDiff = untracked(predicateField.structure.pathKeys).length - predicate.depth;
      for (var i = 0; i < depthDiff; i++) {
        predicateField = predicateField.structure.parent!;
      }
      if (predicate.fn(predicateField.context) != true) return _ignored;
    }
    return logicFn(arg);
  };
}

/// All the logic attached to a field.
class LogicContainer {
  LogicContainer(this._predicates)
      : hidden = BooleanOrLogic(_predicates),
        disabledReasons = ArrayMergeLogic<DisabledReason>(_predicates),
        readonly = BooleanOrLogic(_predicates),
        syncErrors = ArrayMergeIgnoreLogic.ignoreNull<ValidationError>(_predicates),
        syncTreeErrors = ArrayMergeIgnoreLogic.ignoreNull<ValidationError>(_predicates),
        asyncErrors = ArrayMergeIgnoreLogic.ignoreNull<Object>(_predicates);

  final List<BoundPredicate> _predicates;
  final BooleanOrLogic hidden;
  final ArrayMergeLogic<DisabledReason> disabledReasons;
  final BooleanOrLogic readonly;
  final ArrayMergeIgnoreLogic<ValidationError> syncErrors;
  final ArrayMergeIgnoreLogic<ValidationError> syncTreeErrors;

  /// [ValidationError]s or [pendingValidation].
  final ArrayMergeIgnoreLogic<Object> asyncErrors;
  final Map<MetadataKey<Object?, Object?, Object?>, AbstractLogic<Object?>> _metadata = {};

  bool hasAnyLogic() =>
      hidden.hasRules() ||
      disabledReasons.hasRules() ||
      readonly.hasRules() ||
      syncErrors.hasRules() ||
      syncTreeErrors.hasRules() ||
      asyncErrors.hasRules() ||
      _metadata.isNotEmpty;

  bool hasMetadata(MetadataKey<Object?, Object?, Object?> key) => _metadata.containsKey(key);
  bool hasMetadataKeys() => _metadata.isNotEmpty;
  Iterable<MetadataKey<Object?, Object?, Object?>> getMetadataKeys() => _metadata.keys;

  AbstractLogic<A> getMetadata<A>(MetadataKey<Object?, Object?, A> key) {
    final existing = _metadata[key];
    if (existing != null) return existing as AbstractLogic<A>;
    final logic = key.createMergeLogic(_predicates);
    _metadata[key] = logic;
    return logic;
  }

  void mergeIn(LogicContainer other) {
    hidden.mergeIn(other.hidden);
    disabledReasons.mergeIn(other.disabledReasons);
    readonly.mergeIn(other.readonly);
    syncErrors.mergeIn(other.syncErrors);
    syncTreeErrors.mergeIn(other.syncTreeErrors);
    asyncErrors.mergeIn(other.asyncErrors);
    for (final entry in other._metadata.entries) {
      getMetadata(entry.key).mergeIn(entry.value);
    }
  }
}

/// Internal helper used by field nodes.
FieldNode unwrapFieldTree(FieldTree<Object?> tree) => tree as FieldNode;
