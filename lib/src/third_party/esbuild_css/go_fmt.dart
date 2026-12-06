// Go-compatible number formatting used by the esbuild CSS port.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

/// Go's `fmt.Sprintf("%.<digits>f", x)` / `strconv.FormatFloat(x, 'f',
/// digits, 64)`: the exact binary value rounded to [digits] decimals, ties
/// to even. Dart's [double.toStringAsFixed] rounds exact ties away from zero
/// and switches to exponents at 1e21, so both cases are handled here.
String formatFixed(double x, int digits) {
  if (x.isNaN) return 'NaN';
  if (x.isInfinite) return x > 0 ? '+Inf' : '-Inf';
  if (x.abs() >= 1e21) {
    // Every double this large is an integer.
    final whole = BigInt.from(x).toString();
    return digits > 0 ? '$whole.${'0' * digits}' : whole;
  }
  final rounded = x.toStringAsFixed(digits);

  // An exact tie needs at most digits+1 fractional bits (multiplying by a
  // power of two is exact), and then digits+1 decimals print it exactly.
  final scaled = x * _pow2(digits + 1);
  if (scaled != scaled.truncateToDouble()) return rounded;
  final exact = x.toStringAsFixed(digits + 1);
  if (exact.codeUnitAt(exact.length - 1) != 0x35 /* 5 */) return rounded;

  // A tie: keep the truncated value when its last digit is even.
  var truncated = exact.substring(0, exact.length - 1);
  if (truncated.endsWith('.')) {
    truncated = truncated.substring(0, truncated.length - 1);
  }
  final last = truncated.codeUnitAt(truncated.length - 1) - 0x30;
  return last.isEven ? truncated : rounded;
}

double _pow2(int n) {
  var r = 1.0;
  for (var i = 0; i < n; i++) {
    r *= 2;
  }
  return r;
}

/// Go's `fmt.Sprintf("%0<width>x", v)`.
String hexPadded(int v, int width) => v.toRadixString(16).padLeft(width, '0');
