// Port of angular/packages/forms/signals/src/api/rules/validation/
// min.ts, max.ts, min_date.ts and max_date.ts.
import '../../types.dart';
import '../metadata.dart';
import 'util.dart';
import 'validate.dart';
import 'validation_errors.dart';

/// Requires the number at [path] to be at least [minValue] (a `num` or a
/// `num? Function(FieldContext)`). `null`/NaN values are not validated.
void min<TValue extends num?>(SchemaPath<TValue> path, Object minValue,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final minMemo = createMetadataKey<num?>();
  metadata(path, minMemo, (ctx) {
    if (when != null && !when(ctx)) return null;
    return getOption<num>(minValue, ctx);
  });
  metadata(path, MIN_NUMBER, (ctx) => ctx.state.metadata(minMemo)!());
  metadata(path, MIN, (_) => MIN_NUMBER);
  validate<TValue>(path, (ctx) {
    final value = ctx.value();
    if (value == null || value.isNaN) return null;
    final min = ctx.state.metadata(minMemo)!();
    if (min == null || min.isNaN) return null;
    if (value < min) return validatorError(error, message, ctx, (m) => minError(min, message: m));
    return null;
  });
}

/// Requires the number at [path] to be at most [maxValue] (a `num` or a
/// `num? Function(FieldContext)`). `null`/NaN values are not validated.
void max<TValue extends num?>(SchemaPath<TValue> path, Object maxValue,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final maxMemo = createMetadataKey<num?>();
  metadata(path, maxMemo, (ctx) {
    if (when != null && !when(ctx)) return null;
    return getOption<num>(maxValue, ctx);
  });
  metadata(path, MAX_NUMBER, (ctx) => ctx.state.metadata(maxMemo)!());
  metadata(path, MAX, (_) => MAX_NUMBER);
  validate<TValue>(path, (ctx) {
    final value = ctx.value();
    if (value == null || value.isNaN) return null;
    final max = ctx.state.metadata(maxMemo)!();
    if (max == null || max.isNaN) return null;
    if (value > max) return validatorError(error, message, ctx, (m) => maxError(max, message: m));
    return null;
  });
}

/// Requires the date at [path] to be on or after [minDateValue] (a
/// `DateTime` or a `DateTime? Function(FieldContext)`).
void minDate<TValue extends DateTime?>(SchemaPath<TValue> path, Object minDateValue,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final minMemo = createMetadataKey<DateTime?>();
  metadata(path, minMemo, (ctx) {
    if (when != null && !when(ctx)) return null;
    return getOption<DateTime>(minDateValue, ctx);
  });
  metadata(path, MIN_DATE, (ctx) => ctx.state.metadata(minMemo)!());
  metadata(path, MIN, (_) => MIN_DATE);
  validate<TValue>(path, (ctx) {
    final value = ctx.value();
    if (value == null) return null;
    final min = ctx.state.metadata(minMemo)!();
    if (min == null) return null;
    if (value.isBefore(min)) return validatorError(error, message, ctx, (m) => minDateError(min, message: m));
    return null;
  });
}

/// Requires the date at [path] to be on or before [maxDateValue] (a
/// `DateTime` or a `DateTime? Function(FieldContext)`).
void maxDate<TValue extends DateTime?>(SchemaPath<TValue> path, Object maxDateValue,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final maxMemo = createMetadataKey<DateTime?>();
  metadata(path, maxMemo, (ctx) {
    if (when != null && !when(ctx)) return null;
    return getOption<DateTime>(maxDateValue, ctx);
  });
  metadata(path, MAX_DATE, (ctx) => ctx.state.metadata(maxMemo)!());
  metadata(path, MAX, (_) => MAX_DATE);
  validate<TValue>(path, (ctx) {
    final value = ctx.value();
    if (value == null) return null;
    final max = ctx.state.metadata(maxMemo)!();
    if (max == null) return null;
    if (value.isAfter(max)) return validatorError(error, message, ctx, (m) => maxDateError(max, message: m));
    return null;
  });
}
