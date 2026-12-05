// Port of angular/packages/common/src/pipes/i18n_select_pipe.ts.
import '../../core/metadata.dart';
import '../pipe_transform.dart';

/// Generic selector that displays the string that matches the current value.
///
/// If none of the keys of the `mapping` match the `value`, then the content
/// of the `other` key is returned when present, otherwise an empty string is
/// returned.
@Pipe('i18nSelect')
class I18nSelectPipe implements PipeTransform {
  const I18nSelectPipe();

  /// [value] is a string to be internationalized; [mapping] an object that
  /// indicates the text that should be displayed for different values of
  /// the provided `value`.
  String transform(String? value, Map<String, String> mapping) {
    if (value == null) return '';

    final match = mapping[value];
    if (match != null) return match;

    final other = mapping['other'];
    if (other != null) return other;

    return '';
  }
}
