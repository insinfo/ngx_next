// Port of angular/packages/forms/signals/src/api/rules/validation/
// validate_async.ts and validate_http.ts.
import '../../../../../core/signals/signals.dart';
import '../../../field/node.dart';
import '../../../field/validation.dart';
import '../../../schema/logic.dart';
import '../../../schema/path_node.dart';
import '../../../schema/schema.dart';
import '../../../util/resource.dart';
import '../../types.dart';
import '../metadata.dart';

/// Maps the result of an async validation to errors.
typedef MapToErrorsFn<TValue, TResult> = TreeValidationResult Function(TResult result, FieldContext<TValue> ctx);

/// Options of [validateAsync] (Angular's `AsyncValidatorOptions`).
class AsyncValidatorOptions<TValue, TParams, TResult> {
  const AsyncValidatorOptions({
    required this.params,
    required this.factory,
    required this.onSuccess,
    required this.onError,
    this.debounce,
    this.when,
  });

  /// Computes the params of the validation; `null` skips it.
  final TParams? Function(FieldContext<TValue> ctx) params;

  /// Debounces the params: milliseconds (`int`) or a function, see
  /// [DebounceTimer].
  final DebounceTimer<TParams?>? debounce;

  /// Creates the resource that runs the validation (e.g. with [resource]).
  final Resource<TResult?> Function(Signal<TParams?> params) factory;
  final MapToErrorsFn<TValue, TResult> onSuccess;
  final TreeValidationResult Function(Object? error, FieldContext<TValue> ctx) onError;
  final LogicFn<TValue, bool>? when;
}

/// Adds an asynchronous validator to [path], backed by a [Resource]. It runs
/// only while the field is valid synchronously; while loading, the field is
/// pending.
void validateAsync<TValue, TParams, TResult>(
    SchemaPath<TValue> path, AsyncValidatorOptions<TValue, TParams, TResult> opts) {
  assertPathIsCurrent(path);
  final pathNode = FieldPathNode.unwrapFieldPath(path);
  final resourceKey = createManagedMetadataKey<Resource<TResult?>, TParams?>((_, params) {
    final debounce = opts.debounce;
    if (debounce != null) {
      final debouncedResource = debounced<TParams?>(params.call, debounce);
      final wrappedParams = computed<TParams?>(() => chainResource(debouncedResource));
      return opts.factory(wrappedParams);
    }
    return opts.factory(params);
  });
  resourceKey.isAsyncValidationResource = true;

  metadata(path, resourceKey, (ctx) {
    final node = ctx.stateOf(path) as FieldNode;
    final validationState = node.validationState;
    if (validationState.shouldSkipValidation() || !validationState.syncValid()) return null;
    final when = opts.when;
    if (when != null && !when(ctx)) return null;
    return opts.params(ctx);
  });

  pathNode.builder.addAsyncErrorRule((ctx) {
    final res = ctx.node.metadata(resourceKey)!;
    final typedCtx = ctx as FieldContext<TValue>;
    switch (res.status()) {
      case ResourceStatus.idle:
        return null;
      case ResourceStatus.loading:
      case ResourceStatus.reloading:
        return pendingValidation;
      case ResourceStatus.resolved:
      case ResourceStatus.local:
        if (!res.hasValue()) return null;
        return addDefaultField(opts.onSuccess(res.value() as TResult, typedCtx), ctx.node.fieldTree);
      case ResourceStatus.error:
        return addDefaultField(opts.onError(res.error(), typedCtx), ctx.node.fieldTree);
    }
  });
}
