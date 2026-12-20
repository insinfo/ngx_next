// Port of less.js `lib/less/functions/color-blending.js`. Apache License 2.0, see LICENSE.

import 'dart:math' as math;

import '../js.dart';
import '../tree/color.dart';
import '../tree/node.dart';
import 'function_caller.dart';
import 'function_registry.dart';

// Color Blending
// ref: http://www.w3.org/TR/compositing-1

/// [cb] is the backdrop and [cs] the source.
typedef _Mode = double Function(double cb, double cs);

LessFunction _blend(_Mode mode) => (FunctionCaller call, Args args) {
      final color1 = _color(args.require(0, 'alpha')), color2 = _color(args.require(1, 'alpha'));
      final ab = color1.alpha;
      final as_ = color2.alpha;
      final ar = as_ + ab * (1 - as_);
      return Color(
          [for (var i = 0; i < 3; i++) _channel(mode, color1.rgb[i] / 255, color2.rgb[i] / 255, ab, as_, ar) * 255],
          ar);
    };

Color _color(Node node) => node is Color ? node : jsUndefined('0');

double _channel(_Mode mode, double cb, double cs, double ab, double as_, double ar) {
  final cr = mode(cb, cs);
  return ar == 0 ? cr : (as_ * cs + ab * (cb - as_ * (cb + cs - cr))) / ar;
}

double _multiply(double cb, double cs) => cb * cs;

double _screen(double cb, double cs) => cb + cs - cb * cs;

double _overlay(double cb, double cs) {
  cb *= 2;
  return cb <= 1 ? _multiply(cb, cs) : _screen(cb - 1, cs);
}

double _softlight(double cb, double cs) {
  var d = 1.0;
  var e = cb;
  if (cs > 0.5) {
    e = 1;
    d = cb > 0.25 ? math.sqrt(cb) : ((16 * cb - 12) * cb + 4) * cb;
  }
  return cb - (1 - 2 * cs) * e * (d - cb);
}

final Map<String, LessFunction> colorBlendFunctions = {
  'multiply': _blend(_multiply),
  'screen': _blend(_screen),
  'overlay': _blend(_overlay),
  'softlight': _blend(_softlight),
  'hardlight': _blend((cb, cs) => _overlay(cs, cb)),
  'difference': _blend((cb, cs) => (cb - cs).abs()),
  'exclusion': _blend((cb, cs) => cb + cs - 2 * cb * cs),

  // non-w3c functions:
  'average': _blend((cb, cs) => (cb + cs) / 2),
  'negation': _blend((cb, cs) => 1 - (cb + cs - 1).abs()),
};
