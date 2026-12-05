// Port of angular/packages/forms/signals/src/api/rules/validation/
// pattern.ts and email.ts.
import '../../types.dart';
import '../metadata.dart';
import 'util.dart';
import 'validate.dart';
import 'validation_errors.dart';

/// Requires the string at [path] to match [pattern] (a `RegExp` or a
/// `RegExp? Function(FieldContext)`). Empty values are not validated.
void pattern<TValue extends String?>(SchemaPath<TValue> path, Object pattern,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  final memo = metadata(path, createMetadataKey<RegExp?>(), (ctx) {
    if (when != null && !when(ctx)) return null;
    return pattern is RegExp ? pattern : getOption<RegExp>(pattern, ctx);
  });
  metadata(path, PATTERN, (ctx) => ctx.state.metadata(memo)!());
  validate<TValue>(path, (ctx) {
    if (isEmpty(ctx.value())) return null;
    final regex = ctx.state.metadata(memo)!();
    if (regex == null) return null;
    if (!regex.hasMatch(ctx.value()!)) {
      return validatorError(error, message, ctx, (m) => patternError(regex, message: m));
    }
    return null;
  });
}

/// Same regular expression as Angular's signal forms (and classic forms'
/// `Validators.email`).
final RegExp _emailRegexp = RegExp(
    r"^(?=.{1,254}$)(?=.{1,64}@)[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+)*@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$");

/// Requires the string at [path] to be an email address. Empty values are
/// not validated.
void email<TValue extends String?>(SchemaPath<TValue> path,
    {LogicFn<TValue, bool>? when, Object? message, Object? error}) {
  validate<TValue>(path, (ctx) {
    if (when != null && !when(ctx)) return null;
    if (isEmpty(ctx.value())) return null;
    if (!_emailRegexp.hasMatch(ctx.value()!)) {
      return validatorError(error, message, ctx, (m) => emailError(message: m));
    }
    return null;
  });
}
