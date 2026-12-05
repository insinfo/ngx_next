// Port of angular/packages/forms/signals/src/api/rules/validation/
// min_length.ts and max_length.ts.
import '../../types.dart';
import '../metadata.dart';
import 'util.dart';
import 'validate.dart';
import 'validation_errors.dart';

/// Requires the string/collection at [path] to have at least [minLength]
/// (an `int` or `int? Function(FieldContext)`) elements. Empty values are
/// not validated.
void minLength<TValue>(SchemaPath<TValue> path, Object minLength,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final memo = metadata(path, createMetadataKey<int?>(), (ctx) {
    if (when != null && !when(ctx)) return null;
    return getOption<int>(minLength, ctx);
  });
  metadata(path, MIN_LENGTH, (ctx) => ctx.state.metadata(memo)!());
  validate<TValue>(path, (ctx) {
    if (isEmpty(ctx.value())) return null;
    final min = ctx.state.metadata(memo)!();
    if (min == null) return null;
    if (getLengthOrSize(ctx.value()) < min) {
      return validatorError(error, message, ctx, (m) => minLengthError(min, message: m));
    }
    return null;
  });
}

/// Requires the string/collection at [path] to have at most [maxLength]
/// (an `int` or `int? Function(FieldContext)`) elements. Empty values are
/// not validated.
void maxLength<TValue>(SchemaPath<TValue> path, Object maxLength,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final memo = metadata(path, createMetadataKey<int?>(), (ctx) {
    if (when != null && !when(ctx)) return null;
    return getOption<int>(maxLength, ctx);
  });
  metadata(path, MAX_LENGTH, (ctx) => ctx.state.metadata(memo)!());
  validate<TValue>(path, (ctx) {
    if (isEmpty(ctx.value())) return null;
    final max = ctx.state.metadata(memo)!();
    if (max == null) return null;
    if (getLengthOrSize(ctx.value()) > max) {
      return validatorError(error, message, ctx, (m) => maxLengthError(max, message: m));
    }
    return null;
  });
}
