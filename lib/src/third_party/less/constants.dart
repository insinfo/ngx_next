// Port of less.js `lib/less/constants.js`. Apache License 2.0, see LICENSE.

/// When operations are evaluated (`math`).
abstract final class LessMath {
  static const int always = 0;

  /// Divisions only in parentheses.
  static const int parensDivision = 1;

  /// Every operation only in parentheses (`strict`).
  static const int parens = 2;
}

/// Which relative URLs are rewritten (`rewriteUrls`).
abstract final class RewriteUrls {
  static const int off = 0;

  /// Those that start with a `.`.
  static const int local = 1;
  static const int all = 2;
}
