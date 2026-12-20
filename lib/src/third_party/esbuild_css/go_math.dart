// Go `math` functions used by the esbuild CSS port.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
// The functions without a comment about their origin are Go's `math` package
// (Copyright 2009 The Go Authors, BSD license; itself from FreeBSD's msun and
// the Cephes library): those of dart:math differ from them in the last bit of
// some results, which is enough to print another color.

import 'dart:math' as math;
import 'dart:typed_data';

const double goPi = math.pi;

double goSqrt(double x) => math.sqrt(x);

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

/// Go's `math.Frexp`: the fraction, in [0.5, 1), and the exponent of [f].
(double, int) goFrexp(double f) {
  if (f == 0 || f.isNaN || f.isInfinite) return (f, 0);
  var exponent = 0;
  if (f.abs() < 2.2250738585072014e-308) {
    f *= 4503599627370496.0; // 1 << 52
    exponent = -52;
  }
  while (f.abs() >= 4294967296.0) {
    f /= 4294967296.0;
    exponent += 32;
  }
  while (f.abs() < 1 / 4294967296.0) {
    f *= 4294967296.0;
    exponent -= 32;
  }
  while (f.abs() >= 1) {
    f /= 2;
    exponent++;
  }
  while (f.abs() < 0.5) {
    f *= 2;
    exponent--;
  }
  return (f, exponent);
}

double _ldexp(double f, int exponent) {
  // In two steps: 2^exponent alone can overflow or underflow.
  final half = exponent ~/ 2;
  return f * math.pow(2.0, half) * math.pow(2.0, exponent - half);
}

const double _ln2Hi = 6.93147180369123816490e-01;
const double _ln2Lo = 1.90821492927058770002e-10;

/// Go's `math.Log` (FreeBSD's `e_log.c`).
double goLog(double x) {
  if (x.isNaN || x == double.infinity) return x;
  if (x < 0) return double.nan;
  if (x == 0) return double.negativeInfinity;
  var (f1, ki) = goFrexp(x);
  if (f1 < math.sqrt2 / 2) {
    f1 *= 2;
    ki--;
  }
  final f = f1 - 1;
  final k = ki.toDouble();
  final s = f / (2 + f);
  final s2 = s * s;
  final s4 = s2 * s2;
  final t1 = s2 *
      (6.666666666666735130e-01 +
          s4 * (2.857142874366239149e-01 + s4 * (1.818357216161805012e-01 + s4 * 1.479819860511658591e-01)));
  final t2 =
      s4 * (3.999999999940941908e-01 + s4 * (2.222219843214978396e-01 + s4 * 1.531383769920937332e-01));
  final r = t1 + t2;
  final hfsq = 0.5 * f * f;
  return k * _ln2Hi - ((hfsq - (s * (hfsq + r) + k * _ln2Lo)) - f);
}

/// Go's `math.Log2`.
double goLog2(double x) {
  final (fraction, exponent) = goFrexp(x);
  // Make sure exact powers of two give an exact answer.
  if (fraction == 0.5) return (exponent - 1).toDouble();
  return goLog(fraction) * (1 / math.ln2) + exponent;
}

/// Go's `math.Exp` (FreeBSD's `e_exp.c`).
double goExp(double x) {
  if (x.isNaN || x == double.infinity) return x;
  if (x == double.negativeInfinity) return 0;
  if (x > 7.09782712893383973096e+02) return double.infinity;
  if (x < -7.45133219101941108420e+02) return 0;
  if (-3.725290298461914e-9 < x && x < 3.725290298461914e-9) return 1 + x;
  const log2e = 1.44269504088896338700e+00;
  final k = x < 0 ? (log2e * x - 0.5).truncate() : (log2e * x + 0.5).truncate();
  final hi = x - k * _ln2Hi;
  final lo = k * _ln2Lo;
  final r = hi - lo;
  final t = r * r;
  final c = r -
      t *
          (1.66666666666666657415e-01 +
              t *
                  (-2.77777777770155933842e-03 +
                      t *
                          (6.61375632143793436117e-05 +
                              t * (-1.65339022054652515390e-06 + t * 4.13813679705723846039e-08))));
  final y = 1 - ((lo - (r * c) / (2 - c)) - hi);
  return _ldexp(y, k);
}

/// Go's `math.Pow`.
double goPow(double x, double y) {
  if (y == 0 || x == 1) return 1;
  if (y == 1) return x;
  if (x.isNaN || y.isNaN) return double.nan;
  if (x == 0 || x.isInfinite || y.isInfinite) return math.pow(x, y).toDouble();
  if (y == 0.5) return math.sqrt(x);
  if (y == -0.5) return 1 / math.sqrt(x);

  var yi = y.abs().truncateToDouble();
  var yf = y.abs() - yi;
  if (yf != 0 && x < 0) return double.nan;
  if (yi >= 9.223372036854775808e18) return math.pow(x, y).toDouble();

  // The answer is a1 * 2**ae.
  var a1 = 1.0;
  var ae = 0;
  if (yf != 0) {
    if (yf > 0.5) {
      yf--;
      yi++;
    }
    a1 = goExp(yf * goLog(x));
  }
  var (x1, xe) = goFrexp(x);
  for (var i = yi.toInt(); i != 0; i >>= 1) {
    if (xe < -4096 || 4096 < xe) {
      // Overflows the exponent.
      ae += xe;
      break;
    }
    if (i.isOdd) {
      a1 *= x1;
      ae += xe;
    }
    x1 *= x1;
    xe <<= 1;
    if (x1 < 0.5) {
      x1 += x1;
      xe--;
    }
  }
  if (y < 0) {
    a1 = 1 / a1;
    ae = -ae;
  }
  return _ldexp(a1, ae);
}

/// The octant of [x], which is positive, and its offset in it.
(int, double) _octant(double x) {
  // Pi/4 split into three parts.
  const pi4a = 7.85398125648498535156e-1;
  const pi4b = 3.77489470793079817668e-8;
  const pi4c = 2.69515142907905952645e-15;
  var j = (x * (4 / math.pi)).truncate();
  if (j.isOdd) j++; // Map zeros to the origin.
  final y = j.toDouble();
  return (j & 7, ((x - y * pi4a) - y * pi4b) - y * pi4c);
}

/// From this value on, Go reduces the arguments in another way, which is not
/// ported: no color has such a hue.
const double _reduceThreshold = 536870912; // 1 << 29

double _sinSeries(double z) {
  final zz = z * z;
  return z +
      z *
          zz *
          ((((((1.58962301576546568060e-10 * zz) + -2.50507477628578072866e-8) * zz + 2.75573136213857245213e-6) *
                              zz +
                          -1.98412698295895385996e-4) *
                      zz +
                  8.33333333332211858878e-3) *
              zz +
              -1.66666666666666307295e-1);
}

double _cosSeries(double z) {
  final zz = z * z;
  return 1.0 -
      0.5 * zz +
      zz *
          zz *
          ((((((-1.13585365213876817300e-11 * zz) + 2.08757008419747316778e-9) * zz + -2.75573141792967388112e-7) *
                              zz +
                          2.48015872888517045348e-5) *
                      zz +
                  -1.38888888888730564116e-3) *
              zz +
              4.16666666666665929218e-2);
}

/// Go's `math.Cos`.
double goCos(double x) {
  if (x.isNaN || x.isInfinite) return double.nan;
  x = x.abs();
  if (x >= _reduceThreshold) return math.cos(x);
  var (j, z) = _octant(x);
  var sign = false;
  if (j > 3) {
    j -= 4;
    sign = !sign;
  }
  if (j > 1) sign = !sign;
  final y = j == 1 || j == 2 ? _sinSeries(z) : _cosSeries(z);
  return sign ? -y : y;
}

/// Go's `math.Sin`.
double goSin(double x) {
  if (x == 0 || x.isNaN) return x;
  if (x.isInfinite) return double.nan;
  var sign = x < 0;
  x = x.abs();
  if (x >= _reduceThreshold) return sign ? -math.sin(x) : math.sin(x);
  var (j, z) = _octant(x);
  if (j > 3) {
    sign = !sign;
    j -= 4;
  }
  final y = j == 1 || j == 2 ? _cosSeries(z) : _sinSeries(z);
  return sign ? -y : y;
}

double _xatan(double x) {
  var z = x * x;
  z = z *
      ((((-8.750608600031904122785e-01 * z + -1.615753718733365076637e+01) * z + -7.500855792314704667340e+01) * z +
                  -1.228866684490136173410e+02) *
              z +
          -6.485021904942025371773e+01) /
      (((((z + 2.485846490142306297962e+01) * z + 1.650270098316988542046e+02) * z + 4.328810604912902668951e+02) * z +
                  4.853903996359136964868e+02) *
              z +
          1.945506571482613964425e+02);
  return x * z + x;
}

double _satan(double x) {
  const moreBits = 6.123233995736765886130e-17;
  const tan3Pi8 = 2.41421356237309504880;
  if (x <= 0.66) return _xatan(x);
  if (x > tan3Pi8) return math.pi / 2 - _xatan(1 / x) + moreBits;
  return math.pi / 4 + _xatan((x - 1) / (x + 1)) + 0.5 * moreBits;
}

/// Go's `math.Atan2`.
double goAtan2(double y, double x) {
  if (y == 0 || x == 0 || !y.isFinite || !x.isFinite) return math.atan2(y, x);
  final t = y / x;
  final q = t == 0 ? t : (t > 0 ? _satan(t) : -_satan(-t));
  if (x < 0) return q <= 0 ? q + math.pi : q - math.pi;
  return q;
}
