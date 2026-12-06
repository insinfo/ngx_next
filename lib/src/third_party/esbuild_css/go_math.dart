// Go `math` functions used by the esbuild CSS port.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
// `cbrt` is ported from Go's `math/cbrt.go` (Copyright 2009 The Go Authors,
// BSD license; itself from FreeBSD's s_cbrt.c).

import 'dart:math' as math;
import 'dart:typed_data';

const double goPi = math.pi;

double goPow(double x, double y) => math.pow(x, y).toDouble();
double goSqrt(double x) => math.sqrt(x);
double goSin(double x) => math.sin(x);
double goCos(double x) => math.cos(x);
double goAtan2(double y, double x) => math.atan2(y, x);

/// Go `math.Min`/`math.Max` (NaN-propagating, -0 < +0), like dart:math.
double goMin(double a, double b) => math.min(a, b);
double goMax(double a, double b) => math.max(a, b);

/// Go `math.Copysign`.
double goCopysign(double a, double b) => b.isNegative ? -a.abs() : a.abs();

final ByteData _bits = ByteData(8);

int _float64bits(double x) {
  _bits.setFloat64(0, x);
  return _bits.getInt64(0);
}

double _float64frombits(int b) {
  _bits.setInt64(0, b);
  return _bits.getFloat64(0);
}

/// Go `math.Cbrt` (portable implementation; Dart has no `cbrt`).
double goCbrt(double x) {
  const b1 = 715094163; // (682-0.03306235651)*2**20
  const b2 = 696219795; // (664-0.03306235651)*2**20
  const c = 5.42857142857142815906e-01; // 19/35
  const d = -7.05306122448979611050e-01; // -864/1225
  const e = 1.41428571428571436819e+00; // 99/70
  const f = 1.60714285714285720630e+00; // 45/28
  const g = 3.57142857142857150787e-01; // 5/14
  const smallestNormal = 2.22507385850720138309e-308; // 2**-1022

  // Special cases.
  if (x == 0 || x.isNaN || x.isInfinite) return x;

  var sign = false;
  if (x < 0) {
    x = -x;
    sign = true;
  }

  // Rough cbrt to 5 bits.
  var t = _float64frombits(_float64bits(x) ~/ 3 + (b1 << 32));
  if (x < smallestNormal) {
    // Subnormal number.
    t = (1 << 54).toDouble();
    t *= x;
    t = _float64frombits(_float64bits(t) ~/ 3 + (b2 << 32));
  }

  // New cbrt to 23 bits.
  var r = t * t / x;
  var s = c + r * t;
  t *= g + f / (s + e + d / s);

  // Chop to 22 bits, make larger than cbrt(x).
  t = _float64frombits((_float64bits(t) & 0x7FFFFFFFC0000000) + (1 << 30));

  // One step newton iteration to 53 bits with error less than 0.667ulps.
  s = t * t; // t*t is exact
  r = x / s;
  final w = t + t;
  r = (r - t) / (w + r); // r-s is exact
  t = t + t * r;

  // Restore the sign bit.
  if (sign) t = -t;
  return t;
}
