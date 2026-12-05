// Port of angular/packages/forms/signals/src/api/rules/validation/util.ts.
import '../../../../../core/signals/signals.dart';
import '../../../field/context.dart';
import '../../types.dart';
import 'validation_errors.dart';

/// Resolves a validator option that is a value, a [LogicFn] or a [Signal]
/// (`opt instanceof Function ? opt(ctx) : opt`; Angular signals are
/// functions, so they are read too).
R? getOption<R>(Object? opt, FieldContext<Object?> ctx) {
  if (opt is Object? Function(FieldNodeContext)) return opt(ctx as FieldNodeContext) as R?;
  if (opt is Signal<Object?>) return opt() as R?;
  return opt as R?;
}

/// Whether [value] counts as empty for `required`.
bool isEmpty(Object? value) {
  if (value is num) return !value.isFinite;
  return value == '' || value == false || value == null;
}

/// Length of a string, collection or map.
int getLengthOrSize(Object? value) {
  if (value is String) return value.length;
  if (value is Iterable) return value.length;
  if (value is Map) return value.length;
  throw ArgumentError.value(value, 'value', 'has no length or size');
}

/// The error of a failing validator: [error] (value or function) if given,
/// otherwise [defaultError] with the resolved [message].
Object? validatorError(
    Object? error, Object? message, FieldContext<Object?> ctx, ValidationError Function(String? message) defaultError) {
  if (error != null) return getOption<Object?>(error, ctx);
  return defaultError(getOption<String>(message, ctx));
}

/// Normalizes a single error or a list of errors.
List<T> normalizeErrors<T>(Object? error) {
  if (error == null) return const [];
  if (error is Iterable) return error.cast<T>().toList(growable: false);
  return [error as T];
}
