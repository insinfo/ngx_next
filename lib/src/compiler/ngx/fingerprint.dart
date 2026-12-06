// 128-bit content fingerprints for the incremental and persistent builds
// (file contents, library shapes, build keys). Not cryptographic: they tell
// apart the versions of a file, which are not adversarial. VM-only (64-bit
// wrapping integer arithmetic).
import 'dart:typed_data';

/// A 128-bit fingerprint (two 64-bit lanes).
final class Fingerprint {
  const Fingerprint(this.a, this.b);

  final int a;
  final int b;

  /// The fingerprint of [bytes] (e.g. a file's content).
  static Fingerprint ofBytes(Uint8List bytes) => (FingerprintBuilder()..addBytes(bytes)).finish();

  /// The fingerprint of the UTF-16 code units of [s].
  static Fingerprint ofString(String s) => (FingerprintBuilder()..addString(s)).finish();

  @override
  bool operator ==(Object other) => other is Fingerprint && other.a == a && other.b == b;

  @override
  int get hashCode => a ^ (b >>> 7);

  @override
  String toString() => '${_hex(a)}${_hex(b)}';

  static String _hex(int v) => (v >>> 32).toRadixString(16).padLeft(8, '0') + (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
}

/// Streams 64-bit words, strings and bytes into a [Fingerprint].
///
/// Two independent xxHash64-style lanes (multiply-rotate-multiply rounds),
/// each finished with the MurmurHash3 avalanche.
final class FingerprintBuilder {
  static const int _p1 = -7046029288634856825; // 0x9E3779B185EBCA87
  static const int _p2 = -4417276706812531889; // 0xC2B2AE3D27D4EB4F
  static const int _p3 = 1609587929392839161; // 0x165667B19E3779F9
  static const int _p4 = -8796714831421723037; // 0x85EBCA77C2B2AE63
  static const int _p5 = 2870177450012600261; // 0x27D4EB2F165667C5

  int _a = _p1 + _p2;
  int _b = _p5;
  int _words = 0;

  static int _rotl(int x, int r) => (x << r) | (x >>> (64 - r));

  /// Adds one 64-bit word.
  void add(int w) {
    _a = _rotl(_a + w * _p2, 31) * _p1;
    _b = _rotl(_b ^ (w * _p4), 27) * _p3 + _p5;
    _words++;
  }

  /// Adds the code units of [s] and its length.
  void addString(String s) => addStringRange(s, 0, s.length);

  /// Adds the code units of `s.substring(start, end)` and its length
  /// (without creating the substring).
  void addStringRange(String s, int start, int end) {
    final whole = start + ((end - start) & ~3);
    var i = start;
    for (; i < whole; i += 4) {
      add(s.codeUnitAt(i) |
          (s.codeUnitAt(i + 1) << 16) |
          (s.codeUnitAt(i + 2) << 32) |
          (s.codeUnitAt(i + 3) << 48));
    }
    var tail = 0;
    for (var shift = 0; i < end; i++, shift += 16) {
      tail |= s.codeUnitAt(i) << shift;
    }
    add(tail);
    add(end - start);
  }

  /// Adds [bytes] and their length.
  void addBytes(Uint8List bytes) {
    final n = bytes.length;
    final whole = n ~/ 8;
    if (Endian.host == Endian.little && bytes.offsetInBytes % 8 == 0) {
      final words = bytes.buffer.asUint64List(bytes.offsetInBytes, whole);
      for (var i = 0; i < whole; i++) {
        add(words[i]);
      }
    } else {
      final data = ByteData.sublistView(bytes);
      for (var i = 0; i < whole; i++) {
        add(data.getUint64(i * 8, Endian.little));
      }
    }
    var tail = 0;
    for (var i = whole * 8, shift = 0; i < n; i++, shift += 8) {
      tail |= bytes[i] << shift;
    }
    add(tail);
    add(n);
  }

  /// Adds a fingerprint.
  void addFingerprint(Fingerprint f) {
    add(f.a);
    add(f.b);
  }

  static int _avalanche(int h) {
    h ^= h >>> 33;
    h *= -49064778989728563; // 0xFF51AFD7ED558CCD
    h ^= h >>> 33;
    h *= -4265267296055464877; // 0xC4CEB9FE1A85EC53
    h ^= h >>> 33;
    return h;
  }

  Fingerprint finish() {
    final a = _avalanche(_a ^ _words);
    final b = _avalanche(_b + a);
    return Fingerprint(a, b);
  }
}
