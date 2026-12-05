// Port of angular/packages/common/src/pipes/case_conversion_pipes.ts.
import '../../core/metadata.dart';
import '../pipe_transform.dart';

/// Transforms text to all lower case.
///
/// ```html
/// {{ 'Some Text' | lowercase }}  <!-- some text -->
/// ```
@Pipe('lowercase')
class LowerCasePipe implements PipeTransform {
  const LowerCasePipe();

  /// [value] is the string to transform to lower case.
  String? transform(String? value) {
    if (value == null) return null;
    return value.toLowerCase();
  }
}

// Matches any Unicode word and number (Angular's transpiled ES5 form of
// /[0-9\p{L}]\S*/gu).
final RegExp _unicodeWordMatch = RegExp(r'[0-9\p{L}]\S*', unicode: true);

/// Transforms text to title case. Capitalizes the first letter of each word
/// and transforms the rest of the word to lower case. Words are delimited by
/// any whitespace character, such as a space, tab, or line-feed character.
@Pipe('titlecase')
class TitleCasePipe implements PipeTransform {
  const TitleCasePipe();

  /// [value] is the string to transform to title case.
  String? transform(String? value) {
    if (value == null) return null;
    // `txt[0]` is a UTF-16 code unit, as in JS.
    return value.replaceAllMapped(_unicodeWordMatch, (m) {
      final txt = m[0]!;
      return txt.substring(0, 1).toUpperCase() + txt.substring(1).toLowerCase();
    });
  }
}

/// Transforms text to all upper case.
@Pipe('uppercase')
class UpperCasePipe implements PipeTransform {
  const UpperCasePipe();

  /// [value] is the string to transform to upper case.
  String? transform(String? value) {
    if (value == null) return null;
    return value.toUpperCase();
  }
}
