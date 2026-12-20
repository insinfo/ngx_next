// Port of less.js `lib/less/functions/number.js`. Apache License 2.0, see LICENSE.

import 'dart:math' as math;

import '../js.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/dimension.dart';
import '../tree/node.dart';
import 'function_caller.dart';
import 'function_registry.dart';
import 'math.dart';

LessFunction _minMax({required bool isMin}) => (call, args) {
      try {
        return _find(call, [...args.list], isMin: isMin);
      } on LessError {
        return null;
      }
    };

Object? _find(FunctionCaller call, List<Node> args, {required bool isMin}) {
  if (args.isEmpty) throw LessError(type: 'Argument', message: 'one or more arguments required');

  // elems only contains original argument values.
  final order = <Dimension>[];
  // key is the unit.toString() for unified Dimension values,
  // value is the index into the order array.
  final values = <String, int>{};
  String? unitStatic;
  String? unitClone;

  Dimension unify(Dimension dimension) => dimension.unit.isEmpty && unitClone != null
      ? Dimension.withUnit(dimension.number, unitClone).unify()
      : dimension.unify();

  for (var i = 0; i < args.length; i++) {
    final current = args[i];
    if (current is! Dimension) {
      final items = current.value;
      if (items is! List<Node>) throw LessError(type: 'Argument', message: 'incompatible types');
      args.addAll([...items]);
      continue;
    }
    final currentUnified = unify(current);
    var unit = currentUnified.unit.toString();
    if (unit.isEmpty && unitStatic != null) unit = unitStatic;
    if (unit.isNotEmpty && (unitStatic == null || order[0].unify().unit.isEmpty)) unitStatic = unit;
    if (unit.isNotEmpty && unitClone == null) unitClone = current.unit.toString();
    final j = values.containsKey('') && unit.isNotEmpty && unit == unitStatic ? values[''] : values[unit];
    if (j == null) {
      if (unitStatic != null && unit != unitStatic) {
        throw LessError(type: 'Argument', message: 'incompatible types');
      }
      values[unit] = order.length;
      order.add(current);
      continue;
    }
    final reference = unify(order[j]).number;
    if (isMin ? currentUnified.number < reference : currentUnified.number > reference) order[j] = current;
  }
  if (order.length == 1) return order[0];
  final texts = [for (final dimension in order) dimension.toCSS(call.context)];
  return Anonymous('${isMin ? 'min' : 'max'}(${texts.join(call.context.compress ? ',' : ', ')})');
}

final Map<String, LessFunction> numberFunctions = {
  'min': _minMax(isMin: true),
  'max': _minMax(isMin: false),
  'convert': (call, args) {
    final value = args.require(0, 'convertTo');
    if (value is! Dimension) jsTypeError('val.convertTo is not a function');
    final unit = args.require(1).value;
    return unit is String ? value.convertToUnit(unit) : value.convertTo(const {});
  },
  'pi': (call, args) => Dimension(math.pi),
  'mod': (call, args) {
    final a = args.require(0);
    return Dimension(args.number(0).remainder(args.number(1)), a is Dimension ? a.unit.clone() : null);
  },
  'pow': (call, args) {
    final x = args[0], y = args[1];
    if (x is! Dimension || y is! Dimension) {
      throw LessError(type: 'Argument', message: 'arguments must be numbers');
    }
    return Dimension(math.pow(x.number, y.number).toDouble(), x.unit.clone());
  },
  'percentage': (call, args) => mathHelper((v) => v * 100, '%', args[0]),
};
