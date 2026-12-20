// Subresource Integrity (https://www.w3.org/TR/SRI/) of the responses of the
// server's backend, as Node's fetch verifies them.
import 'dart:convert';

import '../sha256.dart';
import 'sha512.dart';

/// The body of a response does not match the `integrity` of its request.
class IntegrityException implements Exception {
  const IntegrityException(this.url);

  final String url;

  @override
  String toString() => 'The response of $url does not match the integrity metadata of the request.';
}

/// The hashes that the body of a response may have.
class IntegrityMetadata {
  IntegrityMetadata._(this._hash, this._values);

  /// The supported algorithms, the weakest first.
  static final List<(String, List<int> Function(List<int>))> _algorithms = [
    ('sha256', sha256Bytes),
    ('sha384', sha384),
    ('sha512', sha512),
  ];

  static final RegExp _whitespace = RegExp(r'[\t\n\f\r ]+');

  /// The hashes of [metadata] with its strongest algorithm: the others do not
  /// count. Null when it has none that is supported, so nothing is verified.
  static IntegrityMetadata? parse(String? metadata) {
    if (metadata == null) return null;
    var strongest = -1;
    var values = <String>{};
    for (final item in metadata.split(_whitespace)) {
      // `algorithm-value?options`: no option is defined.
      final expression = item.split('?').first;
      final dash = expression.indexOf('-');
      final name = (dash < 0 ? expression : expression.substring(0, dash)).toLowerCase();
      final algorithm = _algorithms.indexWhere((a) => a.$1 == name);
      if (algorithm < 0 || algorithm < strongest) continue;
      if (algorithm > strongest) {
        strongest = algorithm;
        values = {};
      }
      values.add(_normalized(dash < 0 ? '' : expression.substring(dash + 1)));
    }
    return strongest < 0 ? null : IntegrityMetadata._(_algorithms[strongest].$2, values);
  }

  /// [base64] in its usual alphabet and without padding: both alphabets are
  /// accepted, and the padding is optional.
  static String _normalized(String base64) {
    var end = base64.length;
    while (end > 0 && base64.codeUnitAt(end - 1) == 0x3D) {
      end--;
    }
    return base64.substring(0, end).replaceAll('-', '+').replaceAll('_', '/');
  }

  final List<int> Function(List<int>) _hash;
  final Set<String> _values;

  /// Whether [bytes] has one of the hashes.
  bool matches(List<int> bytes) => _values.contains(_normalized(base64.encode(_hash(bytes))));
}
