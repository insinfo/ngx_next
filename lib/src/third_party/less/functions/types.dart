// Port of less.js `lib/less/functions/types.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/color.dart';
import '../tree/detached_ruleset.dart';
import '../tree/dimension.dart';
import '../tree/keyword.dart';
import '../tree/node.dart';
import '../tree/operation.dart';
import '../tree/quoted.dart';
import '../tree/url.dart';
import 'function_registry.dart';

Keyword _bool(bool value) => value ? Keyword.yes : Keyword.no;

Keyword _isUnit(Node? n, String unit) => _bool(n is Dimension && n.unit.equals(unit));

final Map<String, LessFunction> typeFunctions = {
  'isruleset': (call, args) => _bool(args[0] is DetachedRuleset),
  'iscolor': (call, args) => _bool(args[0] is Color),
  'isnumber': (call, args) => _bool(args[0] is Dimension),
  'isstring': (call, args) => _bool(args[0] is Quoted),
  'iskeyword': (call, args) => _bool(args[0] is Keyword),
  'isurl': (call, args) => _bool(args[0] is Url),
  'ispixel': (call, args) => _isUnit(args[0], 'px'),
  'ispercentage': (call, args) => _isUnit(args[0], '%'),
  'isem': (call, args) => _isUnit(args[0], 'em'),
  'isunit': (call, args) {
    final unit = args[1];
    if (unit == null) {
      throw LessError(type: 'Argument', message: 'missing the required second argument to isunit.');
    }
    final name = unit.value;
    if (name is! String) {
      throw LessError(type: 'Argument', message: 'Second argument to isunit should be a unit or a string.');
    }
    return _isUnit(args[0], name);
  },
  'unit': (call, args) {
    final value = args[0], unit = args[1];
    if (value is! Dimension) {
      throw LessError(
          type: 'Argument',
          message: 'the first argument to unit must be a number'
              '${value is Operation ? '. Have you forgotten parenthesis?' : ''}');
    }
    return Dimension.withUnit(
        value.number,
        unit == null
            ? ''
            : unit is Keyword
                ? unit.value as String
                : unit.toCSS(Context()));
  },
  'get-unit': (call, args) {
    final value = args.require(0, 'unit');
    return Anonymous(value is Dimension ? value.unit : null);
  },
};
