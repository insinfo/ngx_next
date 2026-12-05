// Port of angular/packages/forms/signals/src/api/rules/validation/required.ts.
import '../../types.dart';
import '../metadata.dart';
import 'util.dart';
import 'validate.dart';
import 'validation_errors.dart';

/// Requires a non-empty value at [path] (`''`, `false`, `null` and
/// non-finite numbers are empty).
///
/// [message] is a `String` or a `String Function(FieldContext)`; [error] a
/// `ValidationError`, a list of them, or a function returning those.
void required<TValue>(SchemaPath<TValue> path, {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final requiredMemo = metadata(path, createMetadataKey<bool>(), (ctx) => when != null ? when(ctx) : true);
  metadata(path, REQUIRED, (ctx) => ctx.state.metadata(requiredMemo)!()!);
  validate<TValue>(path, (ctx) {
    if (ctx.state.metadata(requiredMemo)!()! && isEmpty(ctx.value())) {
      return validatorError(error, message, ctx, (m) => requiredError(message: m));
    }
    return null;
  });
}
