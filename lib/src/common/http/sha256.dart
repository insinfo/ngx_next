// Synchronous SHA-256 (port of `generateHash` in
// angular/packages/common/http/src/transfer_cache.ts). Works with 32-bit
// arithmetic masked explicitly, so it gives the same result on the VM
// (64-bit ints) and on the web (JS numbers).
import 'dart:convert';
import 'dart:typed_data';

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

const int _mask = 0xFFFFFFFF;

@pragma('vm:prefer-inline')
int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & _mask;

/// The SHA-256 hash of the UTF-8 encoding of [value], as 64 lowercase hex
/// digits.
///
/// A synchronous implementation is needed because the transfer cache lookup
/// must be synchronous (`httpResource` reads it while being created).
String generateHash(String value) {
  final out = StringBuffer();
  for (final x in _digest(utf8.encode(value))) {
    out.write(x.toRadixString(16).padLeft(8, '0'));
  }
  return out.toString();
}

/// The 32 bytes of the SHA-256 hash of [input].
Uint8List sha256Bytes(List<int> input) {
  final out = ByteData(32);
  final words = _digest(input);
  for (var i = 0; i < 8; i++) {
    out.setUint32(i * 4, words[i]);
  }
  return out.buffer.asUint8List();
}

/// The eight words of the hash of [input].
List<int> _digest(List<int> input) {
  final bitLength = input.length * 8;
  // The padded message length is a multiple of 64 bytes.
  final paddedLength = (((input.length + 8) >> 6) + 1) << 6;
  final padded = Uint8List(paddedLength)
    ..setRange(0, input.length, input)
    ..[input.length] = 0x80;
  final view = ByteData.sublistView(padded);
  // 64-bit big-endian length (high word computed without 64-bit shifts so it
  // also works with JS numbers).
  view.setUint32(paddedLength - 8, (bitLength / 0x100000000).floor() & _mask);
  view.setUint32(paddedLength - 4, bitLength & _mask);

  var h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
  var h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;
  final w = Uint32List(64);

  for (var offset = 0; offset < paddedLength; offset += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = view.getUint32(offset + i * 4);
    }
    for (var i = 16; i < 64; i++) {
      final w15 = w[i - 15];
      final s0 = _rotr(w15, 7) ^ _rotr(w15, 18) ^ (w15 >> 3);
      final w2 = w[i - 2];
      final s1 = _rotr(w2, 17) ^ _rotr(w2, 19) ^ (w2 >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & _mask;
    }

    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var i = 0; i < 64; i++) {
      final bigS1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ (~e & _mask & g);
      final temp1 = (h + bigS1 + ch + _k[i] + w[i]) & _mask;
      final bigS0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (bigS0 + maj) & _mask;
      h = g;
      g = f;
      f = e;
      e = (d + temp1) & _mask;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & _mask;
    }

    h0 = (h0 + a) & _mask;
    h1 = (h1 + b) & _mask;
    h2 = (h2 + c) & _mask;
    h3 = (h3 + d) & _mask;
    h4 = (h4 + e) & _mask;
    h5 = (h5 + f) & _mask;
    h6 = (h6 + g) & _mask;
    h7 = (h7 + h) & _mask;
  }

  return [h0, h1, h2, h3, h4, h5, h6, h7];
}
