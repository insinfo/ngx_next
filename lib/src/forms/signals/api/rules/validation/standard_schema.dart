// Port of angular/packages/forms/signals/src/api/rules/validation/
// standard_schema.ts.
//
// Standard Schema (https://standardschema.dev) is a JavaScript interface
// implemented by Zod, Valibot, ArkType, ... Dart has no such ecosystem, so
// the interface is redeclared here: any Dart validation library can
// implement [StandardSchemaV1] to plug into signal forms.
import 'dart:async';

import '../../../../../core/signals/signals.dart';

import '../../types.dart';
import '../metadata.dart';
import '../../../util/resource.dart';
import 'validate.dart';
import 'validate_async.dart';
import 'validation_errors.dart';

/// A schema validating values of type [T] (Standard Schema v1, `~standard`).
abstract class StandardSchemaV1<T> {
  /// Validates [value]; may complete asynchronously.
  FutureOr<StandardSchemaResult<T>> validate(Object? value);
}

/// Result of [StandardSchemaV1.validate]: a value, or issues.
class StandardSchemaResult<T> {
  const StandardSchemaResult.success(T this.value) : issues = null;
  const StandardSchemaResult.failure(List<StandardSchemaIssue> this.issues) : value = null;
  final T? value;
  final List<StandardSchemaIssue>? issues;
}

/// An issue reported by a [StandardSchemaV1].
class StandardSchemaIssue {
  const StandardSchemaIssue(this.message, [this.path]);
  final String message;

  /// Keys (`String` or `int`) from the validated value to the offending
  /// value.
  final List<Object>? path;
}

/// Error for a [StandardSchemaIssue].
class StandardSchemaValidationError extends NgValidationError {
  StandardSchemaValidationError(this.issue, {super.message, super.fieldTree}) : super('standardSchema');
  final StandardSchemaIssue issue;
}

StandardSchemaValidationError standardSchemaError(StandardSchemaIssue issue,
        {String? message, FieldTree<Object?>? fieldTree}) =>
    StandardSchemaValidationError(issue, message: message, fieldTree: fieldTree);

/// Validates the value at [path] with [schema] (a [StandardSchemaV1] or a
/// `StandardSchemaV1? Function(FieldContext)`, or a `Signal` of one), reporting issues on the
/// nested fields they point to.
void validateStandardSchema<TModel>(SchemaPath<TModel> path, Object schema) {
  final memo = metadata(path, createMetadataKey<FutureOr<StandardSchemaResult<Object?>>?>(), (ctx) {
    final resolved = switch (schema) {
      final StandardSchemaV1<Object?> s => s,
      // Angular schemas may be signals (they are functions in JS).
      final Signal<Object?> s => s() as StandardSchemaV1<Object?>?,
      _ => (schema as StandardSchemaV1<Object?>? Function(FieldContext<TModel>))(ctx),
    };
    return resolved?.validate(ctx.value());
  });
  validateTree<TModel>(path, (ctx) {
    final result = ctx.state.metadata(memo)!();
    if (result == null || result is Future) return const <ValidationError>[];
    return [
      for (final issue in result.issues ?? const <StandardSchemaIssue>[])
        _issueToError(ctx.fieldTreeOf<TModel>(path), issue)
    ];
  });
  validateAsync<TModel, Future<StandardSchemaResult<Object?>>, List<StandardSchemaIssue>>(
    path,
    AsyncValidatorOptions(
      params: (ctx) {
        final result = ctx.state.metadata(memo)!();
        return result is Future<StandardSchemaResult<Object?>> ? result : null;
      },
      factory: (params) => resource<List<StandardSchemaIssue>?, Future<StandardSchemaResult<Object?>>>(
        params: (_) => params(),
        loader: (p) async => (await p.params).issues ?? const <StandardSchemaIssue>[],
      ),
      onSuccess: (issues, ctx) => [for (final issue in issues) _issueToError(ctx.fieldTreeOf<TModel>(path), issue)],
      onError: (_, __) => null,
    ),
  );
}

StandardSchemaValidationError _issueToError(FieldTree<Object?> fieldTree, StandardSchemaIssue issue) {
  var target = fieldTree;
  for (final key in issue.path ?? const <Object>[]) {
    target = target[key];
  }
  return standardSchemaError(issue, message: issue.message, fieldTree: target);
}
