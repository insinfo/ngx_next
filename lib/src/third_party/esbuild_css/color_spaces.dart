// Ported from esbuild v0.28.2 `internal/css_parser/css_color_spaces.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// esbuild wraps float64 math in `helpers.F64` to forbid fused multiply-add;
// Dart never fuses, so plain doubles with the same operation order give the
// same results. Go's portable `math.Pow/Sin/Cos/Atan2` may differ from the C
// library by an ulp, which the byte rounding of colors absorbs.
//
// Reference: https://drafts.csswg.org/css-color/#color-conversion-code

part of 'parser.dart';

typedef Color3 = (double, double, double);

enum ColorSpace {
  a98Rgb,
  displayP3,
  hsl,
  hwb,
  lab,
  lch,
  oklab,
  oklch,
  prophotoRgb,
  rec2020,
  srgb,
  srgbLinear,
  xyz,
  xyzD50,
  xyzD65;

  bool get isPolar => switch (this) {
        hsl || hwb || lch || oklch => true,
        _ => false,
      };
}

enum HueMethod { shorterHue, longerHue, increasingHue, decreasingHue }

Color3 linSrgb(double r, double g, double b) {
  double f(double val) {
    final abs = val.abs();
    if (abs < 0.04045) return val / 12.92;
    return goCopysign(goPow((abs + 0.055) / 1.055, 2.4), val);
  }

  return (f(r), f(g), f(b));
}

Color3 gamSrgb(double r, double g, double b) {
  double f(double val) {
    final abs = val.abs();
    if (abs > 0.0031308) {
      return goCopysign(goPow(abs, 1 / 2.4) * 1.055 - 0.055, val);
    }
    return val * 12.92;
  }

  return (f(r), f(g), f(b));
}

Color3 linSrgbToXyz(double r, double g, double b) => multiplyMatrices(const [
      506752.0 / 1228815, 87881.0 / 245763, 12673.0 / 70218, //
      87098.0 / 409605, 175762.0 / 245763, 12673.0 / 175545,
      7918.0 / 409605, 87881.0 / 737289, 1001167.0 / 1053270,
    ], r, g, b);

Color3 xyzToLinSrgb(double x, double y, double z) => multiplyMatrices(const [
      12831.0 / 3959, -329.0 / 214, -1974.0 / 3959, //
      -851781.0 / 878810, 1648619.0 / 878810, 36519.0 / 878810,
      705.0 / 12673, -2585.0 / 12673, 705.0 / 667,
    ], x, y, z);

Color3 linP3(double r, double g, double b) => linSrgb(r, g, b);

Color3 gamP3(double r, double g, double b) => gamSrgb(r, g, b);

Color3 linP3ToXyz(double r, double g, double b) => multiplyMatrices(const [
      608311.0 / 1250200, 189793.0 / 714400, 198249.0 / 1000160, //
      35783.0 / 156275, 247089.0 / 357200, 198249.0 / 2500400,
      0.0 / 1, 32229.0 / 714400, 5220557.0 / 5000800,
    ], r, g, b);

Color3 xyzToLinP3(double x, double y, double z) => multiplyMatrices(const [
      446124.0 / 178915, -333277.0 / 357830, -72051.0 / 178915, //
      -14852.0 / 17905, 63121.0 / 35810, 423.0 / 17905,
      11844.0 / 330415, -50337.0 / 660830, 316169.0 / 330415,
    ], x, y, z);

Color3 linProphoto(double r, double g, double b) {
  double f(double val) {
    const et2 = 16.0 / 512;
    final abs = val.abs();
    if (abs <= et2) return val / 16;
    return goCopysign(goPow(abs, 1.8), val);
  }

  return (f(r), f(g), f(b));
}

Color3 gamProphoto(double r, double g, double b) {
  double f(double val) {
    const et = 1.0 / 512;
    final abs = val.abs();
    if (abs >= et) return goCopysign(goPow(abs, 1 / 1.8), val);
    return val * 16;
  }

  return (f(r), f(g), f(b));
}

Color3 linProphotoToXyz(double r, double g, double b) =>
    multiplyMatrices(const [
      0.7977604896723027, 0.13518583717574031, 0.0313493495815248, //
      0.2880711282292934, 0.7118432178101014, 0.00008565396060525902,
      0.0, 0.0, 0.8251046025104601,
    ], r, g, b);

Color3 xyzToLinProphoto(double x, double y, double z) =>
    multiplyMatrices(const [
      1.3457989731028281, -0.25558010007997534, -0.05110628506753401, //
      -0.5446224939028347, 1.5082327413132781, 0.02053603239147973,
      0.0, 0.0, 1.2119675456389454,
    ], x, y, z);

Color3 linA98rgb(double r, double g, double b) {
  double f(double val) => goCopysign(goPow(val.abs(), 563.0 / 256), val);
  return (f(r), f(g), f(b));
}

Color3 gamA98rgb(double r, double g, double b) {
  double f(double val) => goCopysign(goPow(val.abs(), 256.0 / 563), val);
  return (f(r), f(g), f(b));
}

Color3 linA98rgbToXyz(double r, double g, double b) => multiplyMatrices(const [
      573536.0 / 994567, 263643.0 / 1420810, 187206.0 / 994567, //
      591459.0 / 1989134, 6239551.0 / 9945670, 374412.0 / 4972835,
      53769.0 / 1989134, 351524.0 / 4972835, 4929758.0 / 4972835,
    ], r, g, b);

Color3 xyzToLinA98rgb(double x, double y, double z) => multiplyMatrices(const [
      1829569.0 / 896150, -506331.0 / 896150, -308931.0 / 896150, //
      -851781.0 / 878810, 1648619.0 / 878810, 36519.0 / 878810,
      16779.0 / 1248040, -147721.0 / 1248040, 1266979.0 / 1248040,
    ], x, y, z);

const double _alpha2020 = 1.09929682680944;
const double _beta2020 = 0.018053968510807;

// Go folds untyped constant expressions exactly and rounds once; these are
// the float64 values of `α - 1` and `β*4.5` (plain Dart arithmetic would
// round each operand first and differ in the last bit).
const double _alpha2020Minus1 = 0.09929682680944;
const double _beta2020Times4_5 = 0.0812428582986315;

Color3 lin2020(double r, double g, double b) {
  double f(double val) {
    final abs = val.abs();
    if (abs < _beta2020Times4_5) return val / 4.5;
    return goCopysign(
        goPow((abs + _alpha2020Minus1) / _alpha2020, 1 / 0.45), val);
  }

  return (f(r), f(g), f(b));
}

Color3 gam2020(double r, double g, double b) {
  double f(double val) {
    final abs = val.abs();
    if (abs > _beta2020) {
      return goCopysign(goPow(abs, 0.45) * _alpha2020 - _alpha2020Minus1, val);
    }
    return val * 4.5;
  }

  return (f(r), f(g), f(b));
}

Color3 lin2020ToXyz(double r, double g, double b) => multiplyMatrices(const [
      63426534.0 / 99577255,
      20160776.0 / 139408157,
      47086771.0 / 278816314,
      26158966.0 / 99577255,
      472592308.0 / 697040785,
      8267143.0 / 139408157,
      0.0 / 1,
      19567812.0 / 697040785,
      295819943.0 / 278816314,
    ], r, g, b);

Color3 xyzToLin2020(double x, double y, double z) => multiplyMatrices(const [
      30757411.0 / 17917100,
      -6372589.0 / 17917100,
      -4539589.0 / 17917100,
      -19765991.0 / 29648200,
      47925759.0 / 29648200,
      467509.0 / 29648200,
      792561.0 / 44930125,
      -1921689.0 / 44930125,
      42328811.0 / 44930125,
    ], x, y, z);

Color3 d65ToD50(double x, double y, double z) => multiplyMatrices(const [
      1.0479297925449969, 0.022946870601609652, -0.05019226628920524, //
      0.02962780877005599, 0.9904344267538799, -0.017073799063418826,
      -0.009243040646204504, 0.015055191490298152, 0.7518742814281371,
    ], x, y, z);

Color3 d50ToD65(double x, double y, double z) => multiplyMatrices(const [
      0.955473421488075, -0.02309845494876471, 0.06325924320057072, //
      -0.0283697093338637, 1.0099953980813041, 0.021041441191917323,
      0.012314014864481998, -0.020507649298898964, 1.330365926242124,
    ], x, y, z);

// Go evaluates these untyped constant expressions exactly before rounding
// them to float64 once: `0.3457 / 0.3585` and `(1.0 - 0.3457 - 0.3585) /
// 0.3585` (Dart's `0.3457 / 0.3585` is one ulp larger).
const double d50X = 0.9642956764295676;
const double d50Z = 0.8251046025104602;

Color3 xyzToLab(double x, double y, double z) {
  const eps = 216.0 / 24389;
  const kappa = 24389.0 / 27;

  x = x / d50X;
  z = z / d50Z;

  double f0;
  double f1;
  double f2;
  if (x > eps) {
    f0 = goCbrt(x);
  } else {
    f0 = (x * kappa + 16) / 116;
  }
  if (y > eps) {
    f1 = goCbrt(y);
  } else {
    f1 = (y * kappa + 16) / 116;
  }
  if (z > eps) {
    f2 = goCbrt(z);
  } else {
    f2 = (z * kappa + 16) / 116;
  }

  return (f1 * 116 - 16, (f0 - f1) * 500, (f1 - f2) * 200);
}

Color3 labToXyz(double l, double a, double b) {
  const kappa = 24389.0 / 27;
  const eps = 216.0 / 24389;

  final f1 = (l + 16) / 116;
  final f0 = a / 500 + f1;
  final f2 = f1 - b / 200;

  final f0_3 = f0 * f0 * f0;
  final f2_3 = f2 * f2 * f2;

  double x;
  double y;
  double z;
  if (f0_3 > eps) {
    x = f0_3;
  } else {
    x = (f0 * 116 - 16) / kappa;
  }
  if (l > _kappaTimesEps) {
    y = (l + 16) / 116;
    y = y * y * y;
  } else {
    y = l / kappa;
  }
  if (f2_3 > eps) {
    z = f2_3;
  } else {
    z = (f2 * 116 - 16) / kappa;
  }

  return (x * d50X, y, z * d50Z);
}

// Go folds the untyped constant `κ*ε` exactly: (24389/27)*(216/24389) = 8.
const double _kappaTimesEps = 8.0;

Color3 labToLch(double l, double a, double b) {
  var hue = goAtan2(b, a) * (180 / goPi);
  if (hue < 0) hue = hue + 360;
  return (l, goSqrt(a * a + b * b), hue);
}

Color3 lchToLab(double l, double c, double h) =>
    (l, goCos(h * (goPi / 180)) * c, goSin(h * (goPi / 180)) * c);

Color3 xyzToOklab(double x, double y, double z) {
  const xyzToLms = [
    0.8190224432164319, 0.3619062562801221, -0.12887378261216414, //
    0.0329836671980271, 0.9292868468965546, 0.03614466816999844,
    0.048177199566046255, 0.26423952494422764, 0.6335478258136937,
  ];
  const lmsToOklab = [
    0.2104542553, 0.7936177850, -0.0040720468, //
    1.9779984951, -2.4285922050, 0.4505937099,
    0.0259040371, 0.7827717662, -0.8086757660,
  ];
  final (l, m, s) = multiplyMatrices(xyzToLms, x, y, z);
  return multiplyMatrices(lmsToOklab, goCbrt(l), goCbrt(m), goCbrt(s));
}

Color3 oklabToXyz(double l, double a, double b) {
  const lmsToXyz = [
    1.2268798733741557, -0.5578149965554813, 0.28139105017721583, //
    -0.04057576262431372, 1.1122868293970594, -0.07171106666151701,
    -0.07637294974672142, -0.4214933239627914, 1.5869240244272418,
  ];
  const oklabToLms = [
    0.99999999845051981432,
    0.39633779217376785678,
    0.21580375806075880339,
    1.0000000088817607767,
    -0.1055613423236563494,
    -0.063854174771705903402,
    1.0000000546724109177,
    -0.089484182094965759684,
    -1.2914855378640917399,
  ];
  final (ll, m, s) = multiplyMatrices(oklabToLms, l, a, b);
  return multiplyMatrices(lmsToXyz, ll * ll * ll, m * m * m, s * s * s);
}

Color3 oklabToOklch(double l, double a, double b) => labToLch(l, a, b);

Color3 oklchToOklab(double l, double c, double h) => lchToLab(l, c, h);

Color3 multiplyMatrices(List<double> a, double b0, double b1, double b2) => (
      b0 * a[0] + b1 * a[1] + b2 * a[2],
      b0 * a[3] + b1 * a[4] + b2 * a[5],
      b0 * a[6] + b1 * a[7] + b2 * a[8],
    );

double deltaEok(
    double l1, double a1, double b1, double l2, double a2, double b2) {
  final dl = l1 - l2;
  final da = a1 - a2;
  final db = b1 - b2;
  return goSqrt(dl * dl + da * da + db * db);
}

Color3 gamutMappingXyzToSrgb(double x, double y, double z) {
  final (ox, oy, oz) = xyzToOklab(x, y, z);
  final (originL, originC0, originH) = oklabToOklch(ox, oy, oz);
  var originC = originC0;

  if (originL >= 1 || originL <= 0) return (originL, originL, originL);

  Color3 oklchToSrgb(double l, double c, double h) {
    final (l2, a, b) = oklchToOklab(l, c, h);
    final (x, y, z) = oklabToXyz(l2, a, b);
    final (r, g, b2) = xyzToLinSrgb(x, y, z);
    return gamSrgb(r, g, b2);
  }

  Color3 srgbToOklab(double r, double g, double b) {
    final (r2, g2, b2) = linSrgb(r, g, b);
    final (x, y, z) = linSrgbToXyz(r2, g2, b2);
    return xyzToOklab(x, y, z);
  }

  bool inGamut(double r, double g, double b) =>
      r >= 0 && r <= 1 && g >= 0 && g <= 1 && b >= 0 && b <= 1;

  var (r, g, b) = oklchToSrgb(originL, originC, originH);
  if (inGamut(r, g, b)) return (r, g, b);

  const jnd = 0.02;
  const epsilon = 0.0001;
  var min = 0.0;
  var max = originC;

  double clip(double x) {
    if (x < 0) return 0;
    if (x > 1) return 1;
    return x;
  }

  while (max - min > epsilon) {
    final chroma = (min + max) / 2;
    originC = chroma;

    (r, g, b) = oklchToSrgb(originL, originC, originH);
    if (inGamut(r, g, b)) {
      min = chroma;
      continue;
    }

    final clippedR = clip(r);
    final clippedG = clip(g);
    final clippedB = clip(b);
    final (l1, a1, b1) = srgbToOklab(clippedR, clippedG, clippedB);
    final (l2, a2, b2) = srgbToOklab(r, g, b);
    final e = deltaEok(l1, a1, b1, l2, a2, b2);
    if (e < jnd) return (clippedR, clippedG, clippedB);

    max = chroma;
  }

  return (r, g, b);
}

Color3 hslToRgbSpace(double hue, double sat, double light) {
  hue = hue / 360;
  hue = hue - hue.floorToDouble();
  hue = hue * 360;

  sat = sat / 100;
  light = light / 100;

  double f(double n) {
    var k = hue / 30 + n;
    k = k / 12;
    k = k - k.floorToDouble();
    k = k * 12;
    final a = goMin(light, -light + 1) * sat;
    return light - goMax(-1, goMin(goMin(k - 3, -k + 9), 1)) * a;
  }

  return (f(0), f(8), f(4));
}

Color3 rgbToHsl(double red, double green, double blue) {
  final max = goMax(goMax(red, green), blue);
  final min = goMin(goMin(red, green), blue);
  var hue = double.nan;
  var sat = 0.0;
  final light = (min + max) / 2;
  final d = max - min;

  if (d != 0) {
    final div = goMin(light, -light + 1);
    if (div != 0) sat = (max - light) / div;

    if (max == red) {
      hue = (green - blue) / d;
      if (green < blue) hue = hue + 6;
    } else if (max == green) {
      hue = (blue - red) / d + 2;
    } else if (max == blue) {
      hue = (red - green) / d + 4;
    }

    hue = hue * 60;
  }

  return (hue, sat * 100, light * 100);
}

Color3 hwbToRgbSpace(double hue, double white, double black) {
  white = white / 100;
  black = black / 100;
  if (white + black >= 1) {
    final gray = white / (white + black);
    return (gray, gray, gray);
  }
  final delta = -(white + black) + 1;
  var (r, g, b) = hslToRgbSpace(hue, 100, 50);
  r = delta * r + white;
  g = delta * g + white;
  b = delta * b + white;
  return (r, g, b);
}

Color3 rgbToHwb(double red, double green, double blue) {
  final (h, _, _) = rgbToHsl(red, green, blue);
  final white = goMin(goMin(red, green), blue);
  final black = -goMax(goMax(red, green), blue) + 1;
  return (h, white * 100, black * 100);
}

Color3 xyzToColorSpace(double x, double y, double z, ColorSpace colorSpace) {
  switch (colorSpace) {
    case ColorSpace.a98Rgb:
      final (a, b, c) = xyzToLinA98rgb(x, y, z);
      return gamA98rgb(a, b, c);
    case ColorSpace.displayP3:
      final (a, b, c) = xyzToLinP3(x, y, z);
      return gamP3(a, b, c);
    case ColorSpace.hsl:
      final (a, b, c) = xyzToLinSrgb(x, y, z);
      final (r, g, bl) = gamSrgb(a, b, c);
      return rgbToHsl(r, g, bl);
    case ColorSpace.hwb:
      final (a, b, c) = xyzToLinSrgb(x, y, z);
      final (r, g, bl) = gamSrgb(a, b, c);
      return rgbToHwb(r, g, bl);
    case ColorSpace.lab:
      final (a, b, c) = d65ToD50(x, y, z);
      return xyzToLab(a, b, c);
    case ColorSpace.lch:
      final (a, b, c) = d65ToD50(x, y, z);
      final (l, aa, bb) = xyzToLab(a, b, c);
      return labToLch(l, aa, bb);
    case ColorSpace.oklab:
      return xyzToOklab(x, y, z);
    case ColorSpace.oklch:
      final (l, a, b) = xyzToOklab(x, y, z);
      return oklabToOklch(l, a, b);
    case ColorSpace.prophotoRgb:
      final (a, b, c) = d65ToD50(x, y, z);
      final (r, g, bl) = xyzToLinProphoto(a, b, c);
      return gamProphoto(r, g, bl);
    case ColorSpace.rec2020:
      final (a, b, c) = xyzToLin2020(x, y, z);
      return gam2020(a, b, c);
    case ColorSpace.srgb:
      final (a, b, c) = xyzToLinSrgb(x, y, z);
      return gamSrgb(a, b, c);
    case ColorSpace.srgbLinear:
      return xyzToLinSrgb(x, y, z);
    case ColorSpace.xyz || ColorSpace.xyzD65:
      return (x, y, z);
    case ColorSpace.xyzD50:
      return d65ToD50(x, y, z);
  }
}

Color3 colorSpaceToXyz(double v0, double v1, double v2, ColorSpace colorSpace) {
  switch (colorSpace) {
    case ColorSpace.a98Rgb:
      final (a, b, c) = linA98rgb(v0, v1, v2);
      return linA98rgbToXyz(a, b, c);
    case ColorSpace.displayP3:
      final (a, b, c) = linP3(v0, v1, v2);
      return linP3ToXyz(a, b, c);
    case ColorSpace.hsl:
      final (r, g, b) = hslToRgbSpace(v0, v1, v2);
      final (a, bb, c) = linSrgb(r, g, b);
      return linSrgbToXyz(a, bb, c);
    case ColorSpace.hwb:
      final (r, g, b) = hwbToRgbSpace(v0, v1, v2);
      final (a, bb, c) = linSrgb(r, g, b);
      return linSrgbToXyz(a, bb, c);
    case ColorSpace.lab:
      final (a, b, c) = labToXyz(v0, v1, v2);
      return d50ToD65(a, b, c);
    case ColorSpace.lch:
      final (l, a, b) = lchToLab(v0, v1, v2);
      final (x, y, z) = labToXyz(l, a, b);
      return d50ToD65(x, y, z);
    case ColorSpace.oklab:
      return oklabToXyz(v0, v1, v2);
    case ColorSpace.oklch:
      final (l, a, b) = oklchToOklab(v0, v1, v2);
      return oklabToXyz(l, a, b);
    case ColorSpace.prophotoRgb:
      final (a, b, c) = linProphoto(v0, v1, v2);
      final (x, y, z) = linProphotoToXyz(a, b, c);
      return d50ToD65(x, y, z);
    case ColorSpace.rec2020:
      final (a, b, c) = lin2020(v0, v1, v2);
      return lin2020ToXyz(a, b, c);
    case ColorSpace.srgb:
      final (a, b, c) = linSrgb(v0, v1, v2);
      return linSrgbToXyz(a, b, c);
    case ColorSpace.srgbLinear:
      return linSrgbToXyz(v0, v1, v2);
    case ColorSpace.xyz || ColorSpace.xyzD65:
      return (v0, v1, v2);
    case ColorSpace.xyzD50:
      return d50ToD65(v0, v1, v2);
  }
}
