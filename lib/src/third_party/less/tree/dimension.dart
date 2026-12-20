// Port of less.js `lib/less/tree/dimension.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../data/unit_conversions.dart';
import '../js.dart';
import '../less_error.dart';
import '../visitors/visitor.dart';
import 'color.dart';
import 'node.dart';
import 'unit.dart';

/// A number with a unit
class Dimension extends Node {
  Dimension(double value, [Unit? unit]) : unit = unit ?? Unit() {
    if (value.isNaN) throw LessError(message: 'Dimension is not a number.');
    this.value = value;
    this.unit.parent = this;
  }

  Dimension.withUnit(double value, String unit) : this(value, unit.isEmpty ? Unit() : Unit([unit]));

  @override
  NodeType get type => NodeType.dimension;

  Unit unit;
  double get number => value as double;

  @override
  void accept(TreeVisitor visitor) => unit = visitor.visit(unit) as Unit;

  Color toColor() => Color([number, number, number]);

  @override
  void genCSS(Context context, CssOutput output) {
    if (context.strictUnits && !unit.isSingular) {
      throw LessError(
          message: 'Multiple units in dimension. Correct the units or use the unit function. Bad unit: $unit');
    }

    final value = Node.fround(context, number);
    var text = jsNumber(value);
    if (value != 0 && value < 0.000001 && value > -0.000001) {
      // would be output 1e-6 etc.
      text = value.toStringAsFixed(20).replaceFirst(_trailingZeros, '');
    }

    if (context.compress) {
      // Zero values doesn't need a unit
      if (value == 0 && unit.isLength) {
        output.add(text);
        return;
      }
      // Float values doesn't need a leading zero
      if (value > 0 && value < 1) text = text.substring(1);
    }

    output.add(text);
    unit.genCSS(context, output);
  }

  static final RegExp _trailingZeros = RegExp(r'0+$');

  /// In an operation between two Dimensions,
  /// we default to the first Dimension's unit,
  /// so `1px + 2` will yield `3px`.
  Dimension operate(Context context, String op, Dimension other) {
    var value = Node.operate(op, number, other.number);
    var unit = this.unit.clone();
    if (op == '+' || op == '-') {
      if (unit.numerator.isEmpty && unit.denominator.isEmpty) {
        unit = other.unit.clone();
        if (this.unit.backupUnit != null) unit.backupUnit = this.unit.backupUnit;
      } else if (other.unit.numerator.isEmpty && unit.denominator.isEmpty) {
        // do nothing
      } else {
        other = other.convertTo(this.unit.usedUnits());
        if (context.strictUnits && other.unit.toString() != unit.toString()) {
          throw LessError(
              message: 'Incompatible units. Change the units or use the unit function. '
                  "Bad units: '$unit' and '${other.unit}'.");
        }
        value = Node.operate(op, number, other.number);
      }
    } else if (op == '*') {
      unit.numerator = [...unit.numerator, ...other.unit.numerator]..sort();
      unit.denominator = [...unit.denominator, ...other.unit.denominator]..sort();
      unit.cancel();
    } else if (op == '/') {
      unit.numerator = [...unit.numerator, ...other.unit.denominator]..sort();
      unit.denominator = [...unit.denominator, ...other.unit.numerator]..sort();
      unit.cancel();
    }
    return Dimension(value, unit);
  }

  @override
  bool get isComparable => true;

  @override
  int? compareTo(Node other) {
    if (other is! Dimension) return null;
    Dimension a = this, b = other;
    if (!unit.isEmpty && !other.unit.isEmpty) {
      a = unify();
      b = other.unify();
      if (!a.unit.equals(b.unit.toString())) return null;
    }
    return a.number < b.number
        ? -1
        : a.number == b.number
            ? 0
            : a.number > b.number
                ? 1
                : null;
  }

  Dimension unify() => convertTo(const {'length': 'px', 'duration': 's', 'angle': 'rad'});

  /// [conversions] has the unit for each group of units.
  Dimension convertTo(Map<String, String> conversions) {
    var value = number;
    final unit = this.unit.clone();
    conversions.forEach((groupName, targetUnit) {
      final group = unitConversions[groupName]!;
      unit.map((atomicUnit, {required denominator}) {
        final factor = group[atomicUnit];
        if (factor == null) return atomicUnit;
        if (denominator) {
          value = value / (factor / group[targetUnit]!);
        } else {
          value = value * (factor / group[targetUnit]!);
        }
        return targetUnit;
      });
    });
    unit.cancel();
    return Dimension(value, unit);
  }

  /// Converts to [unit], when it is one of the known ones.
  Dimension convertToUnit(String unit) {
    var conversions = const <String, String>{};
    unitConversions.forEach((name, group) {
      if (group.containsKey(unit)) conversions = {name: unit};
    });
    return convertTo(conversions);
  }
}
