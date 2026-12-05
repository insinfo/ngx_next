// Port of angular/packages/forms/signals/src/util/parser.ts.
import '../../../core/signals/signals.dart';
import '../api/rules/validation/util.dart';
import '../api/rules/validation/validation_errors.dart';
import '../api/transformed_value.dart';
import 'array.dart';

/// Parses raw control values and keeps the parse errors.
class Parser<TRaw> {
  Parser._(this.errors, this.setRawValue, this.reset);

  /// Errors of the last parse; cleared when the model value changes.
  final Signal<List<ValidationError>> errors;
  final void Function(TRaw rawValue) setRawValue;
  final void Function() reset;
}

Parser<TRaw> createParser<TValue, TRaw>(
  TValue Function() getValue,
  void Function(TValue value) setValue,
  ParseResult<TValue> Function(TRaw raw) parse,
) {
  final errors = linkedSignalFrom<TValue, List<ValidationError>>(
    source: getValue,
    computation: (_, __) => const <ValidationError>[],
    equal: shallowArrayEquals,
  );
  void setRawValue(TRaw rawValue) {
    final result = parse(rawValue);
    errors.set(normalizeErrors<ValidationError>(result.error));
    if (result.hasValue) setValue(result.value as TValue);
    // Setting the value resets the errors (linked to the value): restore.
    errors.set(normalizeErrors<ValidationError>(result.error));
  }

  return Parser<TRaw>._(errors.asReadonly(), setRawValue, () => errors.set(const []));
}
