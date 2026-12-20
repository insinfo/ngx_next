// Port of less.js `lib/less/utils.js`. Apache License 2.0, see LICENSE.
//
// The copies of arrays and objects are Dart's own (`[...list]`), and the
// normalization of options (`copyOptions`) is in `LessOptions`.

/// The 0-based line and column of [index] in [input]; null and -1 when there
/// is no index.
({int? line, int column}) getLocation(int? index, String input) {
  if (index == null) return (line: null, column: -1);
  var n = index + 1;
  var column = -1;
  while (--n >= 0 && (n >= input.length || input.codeUnitAt(n) != 0x0A)) {
    column++;
  }
  var line = 0;
  final end = index < input.length ? index : input.length;
  for (var i = 0; i < end; i++) {
    if (input.codeUnitAt(i) == 0x0A) line++;
  }
  return (line: line, column: column);
}
