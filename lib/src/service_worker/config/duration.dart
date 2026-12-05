// Port of angular/packages/service-worker/config/src/duration.ts.

final RegExp _parseToPairs = RegExp(r'([0-9]+[^0-9]+)');
final RegExp _pairSplit = RegExp(r'^([0-9]+)([dhmsu]+)$');

/// Parses a duration such as `3d6h`, `1h30m` or `500u` into milliseconds.
///
/// Units: `d` (days), `h` (hours), `m` (minutes), `s` (seconds) and `u`
/// (milliseconds). As in Angular, trailing digits without a unit are
/// ignored and an unknown unit throws.
int parseDurationToMs(String duration) {
  var total = 0;
  for (final match in _parseToPairs.allMatches(duration)) {
    final pair = match[0]!;
    final res = _pairSplit.firstMatch(pair);
    if (res == null) {
      throw FormatException('Not a valid duration: $pair');
    }
    final int factor;
    switch (res[2]) {
      case 'd':
        factor = 86400000;
      case 'h':
        factor = 3600000;
      case 'm':
        factor = 60000;
      case 's':
        factor = 1000;
      case 'u':
        factor = 1;
      default:
        throw FormatException('Not a valid duration unit: ${res[2]}');
    }
    total += int.parse(res[1]!) * factor;
  }
  return total;
}
