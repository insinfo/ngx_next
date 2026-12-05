// Message id computation shared by the ngx compiler (`lib/src/compiler/i18n/digest.dart`) and the
// `$localize` runtime (`parseMessage`).
//
// Ported from angular/packages/compiler/src/i18n/digest.ts (`fingerprint`, `computeMsgId`), based
// on Closure's GoogleJsMessageIdGenerator:
// https://github.com/google/closure-compiler/blob/master/src/com/google/javascript/jscomp/GoogleJsMessageIdGenerator.java
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Platform note (bit-exactness):
// Angular computes a 64-bit fingerprint with two 32-bit Jenkins hashes and combines them with
// `BigInt`. Dart `int`s are 64-bit two's complement on the VM but IEEE doubles (53-bit integer
// precision, 32-bit bitwise operators) when compiled to JavaScript. To produce identical ids on
// every platform this implementation never materializes the 64-bit value:
//   * every 32-bit lane operation is masked with `& 0xffffffff` (on the VM `+`, `-` and `<<` would
//     otherwise grow past 32 bits; on the web the same mask is a no-op on already-truncated
//     results and turns negative int32 results into their unsigned equivalent);
//   * the 64-bit rotate / add of `computeMsgId` is done on (hi, lo) pairs with an explicit carry;
//   * the final unsigned 63-bit value is converted to decimal with 16-bit limbs and base-10^4
//     long division, which stays well below 2^53.
// The compiler only runs on the VM, but the runtime may need ids on the web (messages compiled
// without a precomputed id), so the code is written once for both.

import 'dart:convert' show utf8;
import 'dart:typed_data';

const int _mask32 = 0xffffffff;

/// Computes the 64-bit fingerprint of [str] (the UTF-8 bytes of it).
///
/// Returns the value as a [BigInt] (TS returns a `bigint`). Prefer [computeMsgId] for ids: it
/// avoids the `BigInt` allocation.
BigInt fingerprint(String str) {
  final fp = _fingerprint(str);
  return (BigInt.from(fp.hi) << 32) | BigInt.from(fp.lo);
}

/// Computes the message id of [msg] (the serialized message string, e.g. `Hello {$PH}!`) and
/// [meaning], as an unsigned 63-bit decimal string.
///
/// This is the id used by `$localize`, XLIFF 2.0, XMB/XTB and JSON/ARB translation files.
String computeMsgId(String msg, [String meaning = '']) {
  var fp = _fingerprint(msg);
  var hi = fp.hi;
  var lo = fp.lo;

  if (meaning.isNotEmpty) {
    // Rotate the 64-bit message fingerprint one bit to the left and then add the meaning
    // fingerprint.
    final rotatedHi = ((hi << 1) & _mask32) | (lo >> 31);
    final rotatedLo = ((lo << 1) & _mask32) | (hi >> 31);
    final m = _fingerprint(meaning);
    final sumLo = rotatedLo + m.lo;
    final carry = sumLo > _mask32 ? 1 : 0;
    lo = sumLo & _mask32;
    hi = (rotatedHi + m.hi + carry) & _mask32;
  }

  // BigInt.asUintN(63, value)
  hi &= 0x7fffffff;
  return _u64ToDecimal(hi, lo);
}

/// The two 32-bit halves (unsigned) of the 64-bit fingerprint.
({int hi, int lo}) _fingerprint(String str) {
  final bytes = utf8.encode(str);

  var hi = _hash32(bytes, bytes.length, 0);
  var lo = _hash32(bytes, bytes.length, 102072);

  if (hi == 0 && (lo == 0 || lo == 1)) {
    hi = hi ^ 0x130f9bef;
    lo = (lo ^ 0x94a0a928) & _mask32; // TS: lo ^ -0x6b5f56d8 (same 32 bits)
  }
  return (hi: hi, lo: lo);
}

int _u32le(Uint8List b, int i) =>
    b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | ((b[i + 3] << 24) & _mask32);

int _hash32(Uint8List view, int length, int c) {
  var a = 0x9e3779b9;
  var b = 0x9e3779b9;
  var index = 0;

  final end = length - 12;
  for (; index <= end; index += 12) {
    a = (a + _u32le(view, index)) & _mask32;
    b = (b + _u32le(view, index + 4)) & _mask32;
    c = (c + _u32le(view, index + 8)) & _mask32;
    // mix(a, b, c), inlined.
    a = (a - b - c) & _mask32;
    a ^= c >> 13;
    b = (b - c - a) & _mask32;
    b ^= (a << 8) & _mask32;
    c = (c - a - b) & _mask32;
    c ^= b >> 13;
    a = (a - b - c) & _mask32;
    a ^= c >> 12;
    b = (b - c - a) & _mask32;
    b ^= (a << 16) & _mask32;
    c = (c - a - b) & _mask32;
    c ^= b >> 5;
    a = (a - b - c) & _mask32;
    a ^= c >> 3;
    b = (b - c - a) & _mask32;
    b ^= (a << 10) & _mask32;
    c = (c - a - b) & _mask32;
    c ^= b >> 15;
  }

  final remainder = length - index;

  // the first byte of c is reserved for the length
  c = (c + length) & _mask32;

  if (remainder >= 4) {
    a = (a + _u32le(view, index)) & _mask32;
    index += 4;

    if (remainder >= 8) {
      b = (b + _u32le(view, index)) & _mask32;
      index += 4;

      // Partial 32-bit word for c
      if (remainder >= 9) {
        c = (c + (view[index++] << 8)) & _mask32;
      }
      if (remainder >= 10) {
        c = (c + (view[index++] << 16)) & _mask32;
      }
      if (remainder == 11) {
        c = (c + ((view[index++] << 24) & _mask32)) & _mask32;
      }
    } else {
      // Partial 32-bit word for b
      if (remainder >= 5) {
        b = (b + view[index++]) & _mask32;
      }
      if (remainder >= 6) {
        b = (b + (view[index++] << 8)) & _mask32;
      }
      if (remainder == 7) {
        b = (b + (view[index++] << 16)) & _mask32;
      }
    }
  } else {
    // Partial 32-bit word for a
    if (remainder >= 1) {
      a = (a + view[index++]) & _mask32;
    }
    if (remainder >= 2) {
      a = (a + (view[index++] << 8)) & _mask32;
    }
    if (remainder == 3) {
      a = (a + (view[index++] << 16)) & _mask32;
    }
  }

  // return mix(a, b, c)[2]
  a = (a - b - c) & _mask32;
  a ^= c >> 13;
  b = (b - c - a) & _mask32;
  b ^= (a << 8) & _mask32;
  c = (c - a - b) & _mask32;
  c ^= b >> 13;
  a = (a - b - c) & _mask32;
  a ^= c >> 12;
  b = (b - c - a) & _mask32;
  b ^= (a << 16) & _mask32;
  c = (c - a - b) & _mask32;
  c ^= b >> 5;
  a = (a - b - c) & _mask32;
  a ^= c >> 3;
  b = (b - c - a) & _mask32;
  b ^= (a << 10) & _mask32;
  c = (c - a - b) & _mask32;
  c ^= b >> 15;
  return c;
}

/// Decimal representation of the unsigned 64-bit value `hi * 2^32 + lo` (both unsigned 32-bit).
///
/// Uses four 16-bit limbs and repeated division by 10^4 so that every intermediate value stays
/// below 2^31 (exact on the VM and on the web).
String _u64ToDecimal(int hi, int lo) {
  if (hi == 0) return lo.toString();
  var l3 = hi >> 16;
  var l2 = hi & 0xffff;
  var l1 = lo >> 16;
  var l0 = lo & 0xffff;
  final groups = <int>[];
  while (l3 != 0 || l2 != 0 || l1 != 0 || l0 != 0) {
    var r = l3;
    l3 = r ~/ 10000;
    r = ((r - l3 * 10000) << 16) | l2;
    l2 = r ~/ 10000;
    r = ((r - l2 * 10000) << 16) | l1;
    l1 = r ~/ 10000;
    r = ((r - l1 * 10000) << 16) | l0;
    l0 = r ~/ 10000;
    groups.add(r - l0 * 10000);
  }
  final out = StringBuffer(groups.last.toString());
  for (var i = groups.length - 2; i >= 0; i--) {
    out.write(groups[i].toString().padLeft(4, '0'));
  }
  return out.toString();
}
