// Port of angular/packages/common/src/pipes/utils.ts
// (invalidPipeArgumentError, warnIfSignal).
import '../../core/signals/api.dart' show Signal;
import '../errors.dart';
import '../util/console.dart';
import '../util/js.dart';

/// The error thrown when a pipe receives an unsupported argument.
RuntimeError invalidPipeArgumentError(Type type, Object? value) => RuntimeError(
    RuntimeErrorCode.invalidPipeArgument, "InvalidPipeArgument: '${jsToString(value)}' for pipe '${stringify(type)}'");

/// Warns (dev mode) when a pipe that does not unwrap signals receives one.
void warnIfSignal(String pipeName, Object? value) {
  if (value is Signal<Object?>) {
    consoleWarn('The $pipeName does not unwrap signals. Received a signal with value: ${jsToString(value())}');
  }
}
