// Port of less.js `lib/less/functions/default.js`. Apache License 2.0, see LICENSE.

import '../less_error.dart';
import '../tree/keyword.dart';

/// The state of the function `default`, which only the guards of mixins can use.
abstract final class DefaultFunc {
  static bool? value;

  /// Whether the function is called where it cannot be.
  static bool isError = false;

  static Object? eval() {
    if (isError) {
      throw LessError(type: 'Syntax', message: 'it is currently only allowed in parametric mixin guards,');
    }
    return switch (value) { true => Keyword.yes, false => Keyword.no, null => null };
  }

  static void reset() {
    value = null;
    isError = false;
  }
}
