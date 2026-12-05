// Port of angular/packages/service-worker/worker/src/sha1.ts (shared by
// cli/sha1.ts): SHA-1 as used by the Angular service worker for content
// hashes in `ngsw.json` and for manifest hashes.
//
// Angular's implementation is a word-array port of the FIPS 180-4
// algorithm. This one is a block-oriented implementation over a reusable
// `Uint32List` schedule (no intermediate word arrays or strings), producing
// exactly the same digests:
//
// * [sha1Binary] is standard SHA-1 over bytes (hashes of files and fetched
//   resources, so `ngsw.json` stays compatible with `@angular/service-worker`
//   and any standard `sha1sum`);
// * [sha1] hashes a string the way Angular does: each UTF-16 code unit
//   contributes its low byte (`charCodeAt(i) & 0xff`). It is used for
//   manifest hashes (`sha1(JSON.stringify(manifest))`) and by test mocks.
//
// It works identically on the VM (64-bit ints, masked to 32 bits) and with
// dart2js (where bitwise operators already yield unsigned 32-bit values).
//
// WARNING: like Angular's, this is not meant for security sensitive use.
import 'dart:typed_data';

/// SHA-1 of [str] where each UTF-16 code unit contributes its low byte
/// (Angular's `sha1(str)`).
String sha1(String str) {
  final n = str.length;
  final bytes = Uint8List(n);
  for (var i = 0; i < n; i++) {
    bytes[i] = str.codeUnitAt(i) & 0xff;
  }
  return sha1Binary(bytes);
}

/// Standard SHA-1 of [bytes], as a lowercase hex string (Angular's
/// `sha1Binary(buffer)`).
String sha1Binary(List<int> bytes) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final state = _Sha1State();
  final length = data.length;
  final fullBlocks = length >> 6;
  final w = Uint32List(80);
  for (var b = 0; b < fullBlocks; b++) {
    state.block(data, b << 6, w);
  }

  // Final block(s): remaining bytes, 0x80, zero padding and the 64-bit
  // big-endian bit length.
  final rest = length - (fullBlocks << 6);
  final tail = Uint8List(rest < 56 ? 64 : 128);
  for (var i = 0; i < rest; i++) {
    tail[i] = data[(fullBlocks << 6) + i];
  }
  tail[rest] = 0x80;
  final bitLengthHigh = (length >> 29) & 0xffffffff;
  final bitLengthLow = (length << 3) & 0xffffffff;
  final t = tail.length;
  tail[t - 8] = (bitLengthHigh >> 24) & 0xff;
  tail[t - 7] = (bitLengthHigh >> 16) & 0xff;
  tail[t - 6] = (bitLengthHigh >> 8) & 0xff;
  tail[t - 5] = bitLengthHigh & 0xff;
  tail[t - 4] = (bitLengthLow >> 24) & 0xff;
  tail[t - 3] = (bitLengthLow >> 16) & 0xff;
  tail[t - 2] = (bitLengthLow >> 8) & 0xff;
  tail[t - 1] = bitLengthLow & 0xff;
  for (var off = 0; off < t; off += 64) {
    state.block(tail, off, w);
  }
  return state.hex();
}

const String _hexDigits = '0123456789abcdef';

class _Sha1State {
  int h0 = 0x67452301;
  int h1 = 0xefcdab89;
  int h2 = 0x98badcfe;
  int h3 = 0x10325476;
  int h4 = 0xc3d2e1f0;

  void block(Uint8List data, int offset, Uint32List w) {
    for (var j = 0; j < 16; j++) {
      final p = offset + (j << 2);
      w[j] = (data[p] << 24) | (data[p + 1] << 16) | (data[p + 2] << 8) | data[p + 3];
    }
    for (var j = 16; j < 80; j++) {
      final x = w[j - 3] ^ w[j - 8] ^ w[j - 14] ^ w[j - 16];
      w[j] = (x << 1) | (x >> 31);
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4;
    for (var j = 0; j < 80; j++) {
      int f, k;
      if (j < 20) {
        f = (b & c) | ((~b) & d);
        k = 0x5a827999;
      } else if (j < 40) {
        f = b ^ c ^ d;
        k = 0x6ed9eba1;
      } else if (j < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8f1bbcdc;
      } else {
        f = b ^ c ^ d;
        k = 0xca62c1d6;
      }
      final temp = ((((a << 5) | (a >> 27)) & 0xffffffff) + (f & 0xffffffff) + e + k + w[j]) & 0xffffffff;
      e = d;
      d = c;
      c = ((b << 30) | (b >> 2)) & 0xffffffff;
      b = a;
      a = temp;
    }
    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
  }

  String hex() {
    final out = StringBuffer();
    for (final h in [h0, h1, h2, h3, h4]) {
      for (var shift = 28; shift >= 0; shift -= 4) {
        out.writeCharCode(_hexDigits.codeUnitAt((h >> shift) & 0xf));
      }
    }
    return out.toString();
  }
}
