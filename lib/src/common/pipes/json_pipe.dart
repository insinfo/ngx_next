// Port of angular/packages/common/src/pipes/json_pipe.ts.
import '../../core/metadata.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../pipe_transform.dart';
import '../util/json.dart';
import 'invalid_pipe_argument_error.dart';

/// Converts a value into its JSON-format representation. Useful for
/// debugging.
///
/// ```html
/// <pre>{{ object | json }}</pre>
/// ```
@Pipe('json', pure: false)
class JsonPipe implements PipeTransform {
  const JsonPipe();

  /// [value] is a value of any type to convert into a JSON-format string
  /// (`JSON.stringify(value, null, 2)`). Returns null where `JSON.stringify`
  /// returns `undefined` (functions, signals), which renders as ''.
  String? transform(Object? value) {
    if (ngDevModeEnabled) warnIfSignal('JsonPipe', value);
    return jsonStringify(value, '  ');
  }
}
