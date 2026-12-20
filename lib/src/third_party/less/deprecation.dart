// Port of less.js `lib/less/deprecation.js`. Apache License 2.0, see LICENSE.
//
// TODO(less): the table of the descriptions of the deprecations and
// `summarize`, which only the `lessc` command uses.

/// How many times a deprecation is reported per parse.
const int maxRepetitions = 5;

class DeprecationHandler {
  final Map<String, int> _counts = {};

  bool shouldWarn(String deprecationId) {
    final count = (_counts[deprecationId] ?? 0) + 1;
    _counts[deprecationId] = count;
    return count <= maxRepetitions;
  }
}
