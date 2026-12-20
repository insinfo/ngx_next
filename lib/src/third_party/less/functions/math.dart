// Port of less.js `lib/less/functions/math.js`. Apache License 2.0, see LICENSE.

import 'dart:math' as math;

import '../less_error.dart';
import '../tree/dimension.dart';
import '../tree/node.dart';
import '../tree/unit.dart';
import 'function_registry.dart';

/// Port of `math-helper.js`. [unit] is that of the result: that of the argument
/// when it is null.
Object? mathHelper(double Function(double value) fn, String? unit, Node? n, {bool cssEvaluable = false}) {
  if (n is! Dimension) {
    // A runtime CSS value such as var()/env() stays an unevaluated call and
    // cannot be resolved to a number at compile time. Only functions with a
    // CSS equivalent may be left for the browser; the rest (percentage, ceil,
    // floor, round) have no CSS form and keep erroring on such input.
    if (cssEvaluable && n != null && n.type == NodeType.call) return null;
    throw LessError(type: 'Argument', message: 'argument must be a number');
  }
  if (unit == null) return Dimension(fn(n.number), n.unit.clone());
  return Dimension(fn(n.unify().number), unit.isEmpty ? Unit() : Unit([unit]));
}

/// `value.toFixed(digits)`, as a number.
double _toFixed(double value, double digits) {
  final count = digits.isNaN ? 0 : digits.truncate();
  if (count < 0 || count > 100) {
    throw LessError(message: 'toFixed() digits argument must be between 0 and 100');
  }
  // With more than 20 digits it is the same number, and Dart has no more.
  return count > 20 ? value : double.parse(value.toStringAsFixed(count));
}

LessFunction _math(double Function(double value) fn, String? unit, {bool cssEvaluable = true}) =>
    (call, args) => mathHelper(fn, unit, args[0], cssEvaluable: cssEvaluable);

final Map<String, LessFunction> mathFunctions = {
  'ceil': _math((v) => v.ceilToDouble(), null, cssEvaluable: false),
  'floor': _math((v) => v.floorToDouble(), null, cssEvaluable: false),
  'sqrt': _math(math.sqrt, null),
  'abs': _math((v) => v.abs(), null),
  'tan': _math(math.tan, ''),
  'sin': _math(math.sin, ''),
  'cos': _math(math.cos, ''),
  'atan': _math(math.atan, 'rad'),
  'asin': _math(math.asin, 'rad'),
  'acos': _math(math.acos, 'rad'),
  'round': (call, args) {
    final fraction = args[1] == null ? 0.0 : args.number(1);
    return mathHelper((v) => _toFixed(v, fraction), null, args[0]);
  },
};
