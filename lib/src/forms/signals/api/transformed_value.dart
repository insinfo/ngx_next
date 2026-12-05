// Port of angular/packages/forms/signals/src/api/transformed_value.ts.
import '../../../core/authoring.dart';
import '../../../core/di/injector.dart';
import '../../../core/signals/signals.dart';
import '../../directives/shared.dart' show FORM_CONTROL_INTEGRATION, FormControlIntegration;
import '../util/parser.dart';
import 'rules/validation/validation_errors.dart';

export '../../directives/shared.dart' show FORM_CONTROL_INTEGRATION, FormControlIntegration, FormParseError;

/// Result of parsing a raw value: a [value] and/or errors.
class ParseResult<TValue> {
  /// A successful parse.
  const ParseResult.value(TValue this.value)
      : hasValue = true,
        error = null;

  /// A failed parse; [error] is a `ValidationError` or a list of them.
  const ParseResult.error(Object this.error)
      : hasValue = false,
        value = null;

  /// A parse that produced a value and errors.
  const ParseResult(this.value, this.error) : hasValue = true;

  final TValue? value;

  /// Whether [value] was produced (Angular: `value !== undefined`).
  final bool hasValue;
  final Object? error;
}

/// Options of [transformedValue].
class TransformedValueOptions<TValue, TRaw> {
  const TransformedValueOptions({required this.parse, required this.format});
  final ParseResult<TValue> Function(TRaw rawValue) parse;
  final TRaw Function(TValue value) format;
}

/// A raw value signal with parse errors (Angular's `TransformedValueSignal`).
class TransformedValueSignal<TRaw> implements WritableSignal<TRaw> {
  TransformedValueSignal._(this._raw, this._parser);

  final WritableSignal<TRaw> _raw;
  final Parser<TRaw> _parser;

  /// Errors of the last parse.
  Signal<List<ValidationError>> get parseErrors => _parser.errors;

  @override
  TRaw call() => _raw();

  @override
  void set(TRaw newRawValue) {
    _parser.setRawValue(newRawValue);
    _raw.set(newRawValue);
  }

  @override
  void update(TRaw Function(TRaw value) updateFn) => set(updateFn(_raw()));

  @override
  Signal<TRaw> asReadonly() => _raw.asReadonly();
}

/// A signal of the raw (e.g. text) representation of a model signal: writes
/// are parsed into [value]; parse failures become parse errors of the bound
/// field. Must run in the injection context of a custom control.
TransformedValueSignal<TRaw> transformedValue<TValue, TRaw>(
    ModelSignal<TValue> value, TransformedValueOptions<TValue, TRaw> options) {
  final parser = createParser<TValue, TRaw>(value.call, value.set, options.parse);
  final raw = linkedSignal<TRaw>(() => options.format(value()));
  final result = TransformedValueSignal<TRaw>._(raw, parser);
  final integration = inject<FormControlIntegration?>(FORM_CONTROL_INTEGRATION, self: true, optional: true);
  if (integration != null) {
    integration.setParseErrors(parser.errors);
    integration.onReset = (resetValue) {
      parser.reset();
      raw.set(options.format(resetValue != null ? resetValue as TValue : value()));
    };
  }
  return result;
}
