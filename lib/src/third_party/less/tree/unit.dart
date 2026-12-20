// Port of less.js `lib/less/tree/unit.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../data/unit_conversions.dart';
import 'node.dart';

class Unit extends Node {
  Unit([List<String>? numerator, List<String>? denominator, String? backupUnit])
      : numerator = numerator == null ? [] : ([...numerator]..sort()),
        denominator = denominator == null ? [] : ([...denominator]..sort()),
        backupUnit = backupUnit ?? (numerator == null || numerator.isEmpty ? null : numerator[0]);

  @override
  NodeType get type => NodeType.unit;

  List<String> numerator;
  List<String> denominator;

  /// The unit written when the numerator has not exactly one.
  String? backupUnit;

  Unit clone() => Unit(numerator, denominator, backupUnit);

  @override
  void genCSS(Context context, CssOutput output) {
    // Dimension checks the unit is singular and throws an error if in strict math mode.
    final strictUnits = context.strictUnits;
    if (numerator.length == 1) {
      output.add(numerator[0]); // the ideal situation
    } else if (!strictUnits && backupUnit != null) {
      output.add(backupUnit);
    } else if (!strictUnits && denominator.isNotEmpty) {
      output.add(denominator[0]);
    }
  }

  @override
  String toString() => numerator.join('*') + denominator.map((unit) => '/$unit').join();

  bool equals(String unit) => toString().toUpperCase() == unit.toUpperCase();

  static const Set<String> _lengths = {
    'px', 'em', 'ex', 'ch', 'rem', 'in', 'cm', 'mm', 'pc', 'pt', 'vw', 'vh', 'vmin', 'vmax', //
  };

  bool get isLength => _lengths.contains(toCSS(Context()).toLowerCase());

  bool get isEmpty => numerator.isEmpty && denominator.isEmpty;

  bool get isSingular => numerator.length <= 1 && denominator.isEmpty;

  void map(String Function(String atomicUnit, {required bool denominator}) callback) {
    for (var i = 0; i < numerator.length; i++) {
      numerator[i] = callback(numerator[i], denominator: false);
    }
    for (var i = 0; i < denominator.length; i++) {
      denominator[i] = callback(denominator[i], denominator: true);
    }
  }

  /// The unit this has of each group of units.
  Map<String, String> usedUnits() {
    final result = <String, String>{};
    unitConversions.forEach((groupName, group) {
      for (final atomicUnit in numerator.followedBy(denominator)) {
        if (group.containsKey(atomicUnit)) {
          result[groupName] = atomicUnit;
          break;
        }
      }
    });
    return result;
  }

  void cancel() {
    if (numerator.length + denominator.length < 2) return;
    final counter = <String, int>{};
    for (final unit in numerator) {
      counter[unit] = (counter[unit] ?? 0) + 1;
    }
    for (final unit in denominator) {
      counter[unit] = (counter[unit] ?? 0) - 1;
    }
    numerator = [];
    denominator = [];
    counter.forEach((unit, count) {
      for (var i = 0; i < count; i++) {
        numerator.add(unit);
      }
      for (var i = 0; i < -count; i++) {
        denominator.add(unit);
      }
    });
    numerator.sort();
    denominator.sort();
  }
}
