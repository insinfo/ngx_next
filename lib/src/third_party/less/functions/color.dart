// Port of less.js `lib/less/functions/color.js`. Apache License 2.0, see LICENSE.

import 'dart:math' as math;

import '../js.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/color.dart';
import '../tree/dimension.dart';
import '../tree/expression.dart';
import '../tree/node.dart';
import '../tree/operation.dart';
import '../tree/quoted.dart';
import 'function_caller.dart';
import 'function_registry.dart';

double _clamp(double value) => math.min(1, math.max(0, value));

/// A color as [original], with the form it was written in.
Object? _like(Color original, {required double h, required double s, required double l, required double a}) {
  final color = _hsla(h, s, l, a);
  if (color != null) {
    final form = original.value as String?;
    color.value = form != null && (form.startsWith('rgb') || form.startsWith('hsl')) ? form : 'rgb';
  }
  return color;
}

Color _color(Args args, int i, String method) {
  final node = args.require(i, method);
  return node is Color ? node : throw LessError(message: 'Argument cannot be evaluated to a color');
}

Hsla _toHsl(Args args, int i) => _color(args, i, 'toHSL').toHSL();

Hsva _toHsv(Args args, int i) => _color(args, i, 'toHSV').toHSV();

/// The color whose channels are read without a check.
Color _channels(Args args, int i) {
  final node = args.require(i, 'rgb');
  return node is Color ? node : jsUndefined('0');
}

/// [n] is a number or a node.
double _number(Object? n) {
  if (n is Dimension) return n.unit.equals('%') ? n.number / 100 : n.number;
  if (n is double) return n;
  throw LessError(type: 'Argument', message: 'color functions take numbers as parameters');
}

double _scaled(Object? n, double size) => n is Dimension && n.unit.equals('%') ? n.number * size / 100 : _number(n);

/// The components of `rgb(r g b / a)` and of `rgb(r, g, b)`.
(Object?, Object?, Object?, Object?) _components(Args args) {
  final first = args[0];
  if (first is! Expression) return (first, args[1], args[2], 1.0);
  final nodes = first.nodes;
  Node? at(int i) => i < nodes.length ? nodes[i] : null;
  final last = at(2);
  if (last is Operation) return (at(0), at(1), last.operands[0], last.operands[1]);
  return (at(0), at(1), last, 1.0);
}

Color? _rgba(Object? r, Object? g, Object? b, Object? a) {
  try {
    if (r is Color) return Color(r.rgb, g != null ? _number(g) : r.alpha, 'rgba');
    final rgb = [_scaled(r, 255), _scaled(g, 255), _scaled(b, 255)];
    return Color(rgb, _number(a), 'rgba');
  } on LessError {
    return null;
  }
}

Color? _hsla(Object? h, Object? s, Object? l, Object? a) {
  try {
    if (h is Color) return Color(h.rgb, s != null ? _number(s) : h.alpha, 'hsla');

    final hue = _number(h).remainder(360) / 360;
    final saturation = _clamp(_number(s));
    final lightness = _clamp(_number(l));
    final alpha = _clamp(_number(a));
    final m2 = lightness <= 0.5 ? lightness * (saturation + 1) : lightness + saturation - lightness * saturation;
    final m1 = lightness * 2 - m2;

    double channel(double h) {
      h = h < 0 ? h + 1 : (h > 1 ? h - 1 : h);
      if (h * 6 < 1) return m1 + (m2 - m1) * h * 6;
      if (h * 2 < 1) return m2;
      if (h * 3 < 2) return m1 + (m2 - m1) * (2 / 3 - h) * 6;
      return m1;
    }

    return Color([channel(hue + 1 / 3) * 255, channel(hue) * 255, channel(hue - 1 / 3) * 255], alpha, 'hsla');
  } on LessError {
    return null;
  }
}

Color? _hsva(Object? hue, Object? saturation, Object? value, Object? alpha) {
  final h = _number(hue).remainder(360) / 360 * 360;
  final s = _number(saturation), v = _number(value), a = _number(alpha);
  final i = (h / 60).remainder(6).floor();
  if (i < 0) jsUndefined('0');
  final f = h / 60 - i;
  final vs = [v, v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)];
  const perm = [
    [0, 3, 1],
    [2, 0, 1],
    [1, 0, 3],
    [1, 2, 0],
    [3, 1, 0],
    [0, 1, 2],
  ];
  return _rgba(vs[perm[i][0]] * 255, vs[perm[i][1]] * 255, vs[perm[i][2]] * 255, a);
}

/// A function that adds the amount of its second argument to a component: of
/// the component itself with the third one, `relative`.
LessFunction _adjust(Hsla Function(Hsla hsl, double Function(double component) change) apply, int sign) =>
    (call, args) {
      final hsl = _toHsl(args, 0);
      final amount = args.number(1);
      final isRelative = args[2]?.value == 'relative';
      final changed =
          apply(hsl, (component) => _clamp(component + sign * (isRelative ? component * amount / 100 : amount / 100)));
      return _like(args[0] as Color, h: changed.h, s: changed.s, l: changed.l, a: changed.a);
    };

Hsla _s(Hsla c, double Function(double) change) => (h: c.h, s: change(c.s), l: c.l, a: c.a);
Hsla _l(Hsla c, double Function(double) change) => (h: c.h, s: c.s, l: change(c.l), a: c.a);
Hsla _a(Hsla c, double Function(double) change) => (h: c.h, s: c.s, l: c.l, a: change(c.a));

//
// Copyright (c) 2006-2009 Hampton Catlin, Natalie Weizenbaum, and Chris Eppstein
// http://sass-lang.com
//
Color _mix(Color color1, Color color2, double weight) {
  final p = weight / 100.0;
  final w = p * 2 - 1;
  final a = color1.alpha - color2.alpha;
  final w1 = ((w * a == -1 ? w : (w + a) / (1 + w * a)) + 1) / 2.0;
  final w2 = 1 - w1;
  return Color(
      [for (var i = 0; i < 3; i++) color1.rgb[i] * w1 + color2.rgb[i] * w2], color1.alpha * p + color2.alpha * (1 - p));
}

double _weight(Args args, int i) => args[i] == null ? 50 : args.number(i);

Object? _contrast(FunctionCaller call, Args args) {
  final color = args.require(0, 'rgb');
  // filter: contrast(3.2);
  // should be kept as is, so check for color
  if (color is! Color) return null;
  Color colorAt(int i, String name, double channel) => switch (args[i]) {
        null => Color([channel, channel, channel], 1, 'rgba'),
        final Color color => color,
        _ => jsTypeError('$name.luma is not a function'),
      };
  var dark = colorAt(1, 'dark', 0), light = colorAt(2, 'light', 255);

  // Figure out which is actually light and dark:
  if (dark.luma() > light.luma()) (dark, light) = (light, dark);
  final threshold = args[3] == null ? 0.43 : _number(args[3]);
  return color.luma() < threshold ? light : dark;
}

final RegExp _hexColor = RegExp(r'^#([A-Fa-f0-9]{8}|[A-Fa-f0-9]{6}|[A-Fa-f0-9]{3,4})$');

Object? _toColor(FunctionCaller call, Args args) {
  final node = args.require(0);
  final value = node.value;
  if (node is Quoted && _hexColor.hasMatch(node.text)) return Color.hex(node.text.substring(1), node.text);
  final color = node is Color
      ? node
      : Color.fromKeyword(value is String ? value : jsTypeError('keyword.toLowerCase is not a function'));
  if (color == null) {
    throw LessError(type: 'Argument', message: 'argument must be a color keyword or 3|4|6|8 digit hex e.g. #FFF');
  }
  return color..value = null;
}

final Map<String, LessFunction> colorFunctions = {
  'rgb': (call, args) {
    final (r, g, b, a) = _components(args);
    return _rgba(r, g, b, a)?..value = 'rgb';
  },
  'rgba': (call, args) => _rgba(args[0], args[1], args[2], args[3]),
  'hsl': (call, args) {
    final (h, s, l, a) = _components(args);
    return _hsla(h, s, l, a)?..value = 'hsl';
  },
  'hsla': (call, args) => _hsla(args[0], args[1], args[2], args[3]),
  'hsv': (call, args) => _hsva(args[0], args[1], args[2], 1.0),
  'hsva': (call, args) => _hsva(args[0], args[1], args[2], args[3]),

  'hue': (call, args) => Dimension(_toHsl(args, 0).h),
  'saturation': (call, args) => Dimension.withUnit(_toHsl(args, 0).s * 100, '%'),
  'lightness': (call, args) => Dimension.withUnit(_toHsl(args, 0).l * 100, '%'),
  'hsvhue': (call, args) => Dimension(_toHsv(args, 0).h),
  'hsvsaturation': (call, args) => Dimension.withUnit(_toHsv(args, 0).s * 100, '%'),
  'hsvvalue': (call, args) => Dimension.withUnit(_toHsv(args, 0).v * 100, '%'),
  'red': (call, args) => Dimension(_channels(args, 0).rgb[0]),
  'green': (call, args) => Dimension(_channels(args, 0).rgb[1]),
  'blue': (call, args) => Dimension(_channels(args, 0).rgb[2]),
  'alpha': (call, args) => Dimension(_toHsl(args, 0).a),
  'luma': (call, args) {
    final color = args.require(0, 'luma');
    if (color is! Color) jsTypeError('color.luma is not a function');
    return Dimension.withUnit(color.luma() * color.alpha * 100, '%');
  },
  'luminance': (call, args) {
    final color = _channels(args, 0);
    final [r, g, b] = color.rgb;
    final luminance = (0.2126 * r / 255) + (0.7152 * g / 255) + (0.0722 * b / 255);
    return Dimension.withUnit(luminance * color.alpha * 100, '%');
  },

  // filter: saturate(3.2);
  // should be kept as is, so check for color
  'saturate': (call, args) => args.require(0, 'rgb') is Color ? _adjust(_s, 1)(call, args) : null,
  'desaturate': _adjust(_s, -1),
  'lighten': _adjust(_l, 1),
  'darken': _adjust(_l, -1),
  'fadein': _adjust(_a, 1),
  'fadeout': _adjust(_a, -1),
  'fade': (call, args) {
    final hsl = _toHsl(args, 0);
    return _like(args[0] as Color, h: hsl.h, s: hsl.s, l: hsl.l, a: _clamp(args.number(1) / 100));
  },
  'spin': (call, args) {
    final hsl = _toHsl(args, 0);
    final hue = (hsl.h + args.number(1)).remainder(360);
    return _like(args[0] as Color, h: hue < 0 ? 360 + hue : hue, s: hsl.s, l: hsl.l, a: hsl.a);
  },
  'mix': (call, args) {
    final weight = _weight(args, 2);
    return _mix(_color(args, 0, 'toHSL'), _color(args, 1, 'toHSL'), weight);
  },
  'greyscale': (call, args) {
    final hsl = _toHsl(args, 0);
    return _like(args[0] as Color, h: hsl.h, s: _clamp(hsl.s - 1), l: hsl.l, a: hsl.a);
  },
  'contrast': _contrast,
  'argb': (call, args) {
    final color = args.require(0, 'toARGB');
    if (color is! Color) jsTypeError('color.toARGB is not a function');
    return Anonymous(color.toARGB());
  },
  'color': _toColor,
  'tint': (call, args) => _mix(Color([255, 255, 255]), _color(args, 0, 'toHSL'), _weight(args, 1)),
  'shade': (call, args) => _mix(Color([0, 0, 0]), _color(args, 0, 'toHSL'), _weight(args, 1)),
};
