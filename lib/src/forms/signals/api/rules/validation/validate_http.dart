// Port of angular/packages/forms/signals/src/api/rules/validation/
// validate_http.ts.
import '../../../../../common/http/resource/http_resource.dart';
import '../../../../../core/signals/signals.dart';
import '../../types.dart';
import 'validate_async.dart';

/// Options of [validateHttp] (Angular's `HttpValidatorOptions`).
class HttpValidatorOptions<TValue, TResult> {
  const HttpValidatorOptions({
    required this.request,
    required this.onSuccess,
    required this.onError,
    this.parse,
    this.equal,
    this.debounce,
    this.when,
  });

  /// The request to send for the current value: a URL `String`, an
  /// [HttpResourceRequest], or null to skip validation.
  final Object? Function(FieldContext<TValue> ctx) request;

  /// Maps the response to validation errors.
  final MapToErrorsFn<TValue, TResult> onSuccess;

  /// Maps a request error to validation errors.
  final TreeValidationResult Function(Object? error, FieldContext<TValue> ctx) onError;

  /// Parses the JSON response (Angular's `options.parse`).
  final TResult Function(Object? raw)? parse;

  /// Equality of parsed responses (Angular's `options.equal`).
  final ValueEqualityFn<TResult?>? equal;

  /// Debounces the request (a millisecond count or a debounce function).
  final Object? debounce;

  /// Only validates while this returns true.
  final LogicFn<TValue, bool>? when;
}

/// Validates the field at [path] with an HTTP request made by
/// `httpResource` whenever the request computed by [HttpValidatorOptions.request]
/// changes.
void validateHttp<TValue, TResult>(SchemaPath<TValue> path, HttpValidatorOptions<TValue, TResult> opts) {
  final parse = opts.parse;
  validateAsync<TValue, Object, TResult>(
    path,
    AsyncValidatorOptions<TValue, Object, TResult>(
      params: (ctx) => opts.request(ctx),
      debounce: opts.debounce,
      factory: (request) => httpResource.request<TResult?>(
        (ctx) => switch (request()) {
          null => null,
          final String url => HttpResourceRequest(url: url),
          final HttpResourceRequest r => r,
          final Object other => throw ArgumentError.value(
              other, 'request', 'validateHttp requests must be a String URL or an HttpResourceRequest'),
        },
        parse: parse == null ? null : (raw) => parse(raw),
        equal: opts.equal,
      ),
      onSuccess: opts.onSuccess,
      onError: opts.onError,
      when: opts.when,
    ),
  );
}
