// A self-signed TLS certificate for `ngx serve --ssl`, as `ng serve --ssl`
// makes one when no certificate is given. dart:io has no API for it, so the
// key (ECDSA P-256), the signature and the X.509 encoding are done here.
//
// For local development only: the arithmetic is not constant-time.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../paths.dart';

/// PEM files of a certificate and its key.
class CertificateFiles {
  CertificateFiles(this.certificate, this.key);
  final String certificate;
  final String key;
}

/// How long a generated certificate is valid.
const Duration selfSignedValidity = Duration(days: 30);

/// The certificate for [hosts] cached in [directory], generated when there is
/// none, when it is about to expire or when it is for other hosts.
CertificateFiles selfSignedCertificate(String directory, List<String> hosts, {DateTime? now}) {
  final time = (now ?? DateTime.now()).toUtc();
  final files = CertificateFiles(joinPath(directory, 'cert.pem'), joinPath(directory, 'key.pem'));
  final info = File(joinPath(directory, 'info.json'));
  final names = {...hosts, 'localhost', '127.0.0.1', '::1'}.toList();
  if (info.existsSync() && File(files.certificate).existsSync() && File(files.key).existsSync()) {
    try {
      if (jsonDecode(info.readAsStringSync())
          case {'expires': final String expires, 'hosts': final List<Object?> cached}) {
        final end = DateTime.parse(expires);
        if (end.difference(time) > const Duration(days: 1) && cached.join('\n') == names.join('\n')) return files;
      }
    } on FormatException {
      // Generated again below.
    }
  }
  Directory(directory).createSync(recursive: true);
  final generated = generateSelfSigned(names, now: time);
  final key = File(files.key)..writeAsStringSync('');
  // Readable by the user only, before the key is in it.
  if (!Platform.isWindows) Process.runSync('chmod', ['600', key.path]);
  key.writeAsStringSync(generated.key);
  File(files.certificate).writeAsStringSync(generated.certificate);
  info.writeAsStringSync(jsonEncode({'expires': time.add(selfSignedValidity).toIso8601String(), 'hosts': names}));
  return files;
}

/// A new self-signed certificate for [hosts] (DNS names and IP addresses),
/// and its key, in PEM.
({String certificate, String key}) generateSelfSigned(List<String> hosts, {required DateTime now}) {
  final random = Random.secure();
  final d = _randomScalar(random);
  final public = _multiply(d, _g)!;
  final point = [4, ..._fixed(public.$1), ..._fixed(public.$2)];

  final algorithm = _sequence([_oid('1.2.840.10045.4.3.2')]); // ecdsa-with-SHA256
  final keyAlgorithm = _sequence([_oid('1.2.840.10045.2.1'), _oid('1.2.840.10045.3.1.7')]); // P-256
  final name = _sequence([
    _tlv(0x31, _sequence([_oid('2.5.4.10'), _tlv(0x0c, utf8.encode('ngx serve development certificate'))])),
    _tlv(0x31, _sequence([_oid('2.5.4.3'), _tlv(0x0c, utf8.encode(hosts.first))])),
  ]);
  List<int> extension(String oid, List<int> value, {bool critical = false}) => _sequence([
        _oid(oid),
        if (critical) _tlv(0x01, [0xff]),
        _tlv(0x04, value),
      ]);
  final alternatives = [
    for (final host in hosts)
      if (InternetAddress.tryParse(host) case final address?)
        _tlv(0x87, address.rawAddress)
      else
        _tlv(0x82, ascii.encode(host)),
  ];
  final serial = [1 + random.nextInt(0x7f), for (var i = 0; i < 15; i++) random.nextInt(256)];
  final tbs = _sequence([
    _tlv(0xa0, _tlv(0x02, [2])), // v3
    _tlv(0x02, serial),
    algorithm,
    name,
    // An hour ago, for clocks that differ.
    _sequence([_utcTime(now.subtract(const Duration(hours: 1))), _utcTime(now.add(selfSignedValidity))]),
    name,
    _sequence([keyAlgorithm, _tlv(0x03, [0, ...point])]),
    _tlv(
        0xa3,
        _sequence([
          extension('2.5.29.19', _sequence(const []), critical: true), // basicConstraints: not a CA
          extension('2.5.29.15', _tlv(0x03, const [7, 0x80]), critical: true), // digitalSignature
          extension('2.5.29.37', _sequence([_oid('1.3.6.1.5.5.7.3.1')])), // serverAuth
          extension('2.5.29.17', _sequence(alternatives)),
        ])),
  ]);
  final certificate = _sequence([tbs, algorithm, _tlv(0x03, [0, ..._sign(tbs, d, random)])]);
  final key = _sequence([
    _tlv(0x02, [0]),
    keyAlgorithm,
    _tlv(
        0x04,
        _sequence([
          _tlv(0x02, [1]),
          _tlv(0x04, _fixed(d)),
          _tlv(0xa1, _tlv(0x03, [0, ...point])),
        ])),
  ]);
  return (certificate: _pem('CERTIFICATE', certificate), key: _pem('PRIVATE KEY', key));
}

String _pem(String label, List<int> der) {
  final text = base64Encode(der);
  final out = StringBuffer('-----BEGIN $label-----\n');
  for (var i = 0; i < text.length; i += 64) {
    out.writeln(text.substring(i, min(i + 64, text.length)));
  }
  out.writeln('-----END $label-----');
  return out.toString();
}

// DER ------------------------------------------------------------------------

List<int> _tlv(int tag, List<int> value) {
  final length = value.length;
  return [
    tag,
    if (length < 0x80)
      length
    else if (length < 0x100) ...[0x81, length]
    else ...[0x82, length >> 8, length & 0xff],
    ...value,
  ];
}

List<int> _sequence(List<List<int>> items) => _tlv(0x30, [for (final item in items) ...item]);

List<int> _oid(String dotted) {
  final parts = dotted.split('.').map(int.parse).toList();
  final out = [parts[0] * 40 + parts[1]];
  for (final part in parts.skip(2)) {
    final bytes = [part & 0x7f];
    for (var rest = part >> 7; rest > 0; rest >>= 7) {
      bytes.insert(0, 0x80 | (rest & 0x7f));
    }
    out.addAll(bytes);
  }
  return _tlv(0x06, out);
}

List<int> _utcTime(DateTime time) {
  String two(int n) => (n % 100).toString().padLeft(2, '0');
  return _tlv(
      0x17,
      ascii.encode('${two(time.year)}${two(time.month)}${two(time.day)}'
          '${two(time.hour)}${two(time.minute)}${two(time.second)}Z'));
}

/// A positive INTEGER.
List<int> _integer(BigInt value) {
  final bytes = _fixed(value).skipWhile((b) => b == 0).toList();
  return _tlv(0x02, [if (bytes.isEmpty || bytes.first >= 0x80) 0, ...bytes]);
}

/// [value] as 32 big-endian bytes.
List<int> _fixed(BigInt value) {
  final hex = value.toRadixString(16).padLeft(64, '0');
  return [for (var i = 0; i < 64; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
}

// ECDSA on P-256 (FIPS 186-4) ------------------------------------------------

BigInt _hex(String text) => BigInt.parse(text, radix: 16);

final BigInt _p = _hex('ffffffff00000001000000000000000000000000ffffffffffffffffffffffff');
final BigInt _n = _hex('ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551');
final (BigInt, BigInt) _g = (
  _hex('6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296'),
  _hex('4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5'),
);

/// In `[1, n - 1]`, uniformly.
BigInt _randomScalar(Random random) {
  while (true) {
    var value = BigInt.zero;
    for (var i = 0; i < 32; i++) {
      value = (value << 8) | BigInt.from(random.nextInt(256));
    }
    if (value > BigInt.zero && value < _n) return value;
  }
}

/// Point addition; null is the point at infinity.
(BigInt, BigInt)? _add((BigInt, BigInt)? a, (BigInt, BigInt)? b) {
  if (a == null) return b;
  if (b == null) return a;
  final (x1, y1) = a;
  final (x2, y2) = b;
  final BigInt slope;
  if (x1 == x2) {
    if ((y1 + y2) % _p == BigInt.zero) return null;
    // The curve's `a` is -3.
    slope = BigInt.from(3) * (x1 * x1 - BigInt.one) * (y1 << 1).modInverse(_p) % _p;
  } else {
    slope = (y2 - y1) * ((x2 - x1) % _p).modInverse(_p) % _p;
  }
  final x = (slope * slope - x1 - x2) % _p;
  return (x, (slope * (x1 - x) - y1) % _p);
}

(BigInt, BigInt)? _multiply(BigInt scalar, (BigInt, BigInt) point) {
  (BigInt, BigInt)? result;
  (BigInt, BigInt)? power = point;
  for (var k = scalar; k > BigInt.zero; k >>= 1) {
    if (k.isOdd) result = _add(result, power);
    power = _add(power, power);
  }
  return result;
}

/// The DER signature of [message].
List<int> _sign(List<int> message, BigInt d, Random random) {
  var z = BigInt.zero;
  for (final byte in sha256(message)) {
    z = (z << 8) | BigInt.from(byte);
  }
  while (true) {
    final k = _randomScalar(random);
    final r = _multiply(k, _g)!.$1 % _n;
    if (r == BigInt.zero) continue;
    final s = k.modInverse(_n) * (z + r * d) % _n;
    if (s == BigInt.zero) continue;
    return _sequence([_integer(r), _integer(s)]);
  }
}

// SHA-256 (FIPS 180-4) -------------------------------------------------------

const List<int> _k = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, //
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

/// The SHA-256 digest of [message].
Uint8List sha256(List<int> message) {
  final length = ((message.length + 8) ~/ 64 + 1) * 64;
  final data = ByteData(length);
  for (var i = 0; i < message.length; i++) {
    data.setUint8(i, message[i]);
  }
  data
    ..setUint8(message.length, 0x80)
    ..setUint64(length - 8, message.length * 8);
  final h = Uint32List.fromList(const [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19, //
  ]);
  final w = Uint32List(64);
  int rotate(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;
  for (var offset = 0; offset < length; offset += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = data.getUint32(offset + i * 4);
    }
    for (var i = 16; i < 64; i++) {
      final a = w[i - 15], b = w[i - 2];
      final s0 = rotate(a, 7) ^ rotate(a, 18) ^ (a >>> 3);
      final s1 = rotate(b, 17) ^ rotate(b, 19) ^ (b >>> 10);
      w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    final v = Uint32List.fromList(h);
    for (var i = 0; i < 64; i++) {
      final e = v[4], a = v[0];
      final s1 = rotate(e, 6) ^ rotate(e, 11) ^ rotate(e, 25);
      final t1 = v[7] + s1 + ((e & v[5]) ^ (~e & v[6])) + _k[i] + w[i];
      final s0 = rotate(a, 2) ^ rotate(a, 13) ^ rotate(a, 22);
      final t2 = s0 + ((a & v[1]) ^ (a & v[2]) ^ (v[1] & v[2]));
      for (var j = 7; j > 0; j--) {
        v[j] = v[j - 1];
      }
      v[4] += t1;
      v[0] = t1 + t2;
    }
    for (var i = 0; i < 8; i++) {
      h[i] += v[i];
    }
  }
  final out = ByteData(32);
  for (var i = 0; i < 8; i++) {
    out.setUint32(i * 4, h[i]);
  }
  return out.buffer.asUint8List();
}
