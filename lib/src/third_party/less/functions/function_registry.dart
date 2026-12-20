// Port of less.js `lib/less/functions/function-registry.js`. Apache License 2.0, see LICENSE.

import '../js.dart';
import '../tree/node.dart';
import 'boolean.dart';
import 'color.dart';
import 'color_blending.dart';
import 'data_uri.dart';
import 'default.dart';
import 'function_caller.dart';
import 'image_size.dart';
import 'list.dart';
import 'math.dart';
import 'number.dart';
import 'string.dart';
import 'style.dart';
import 'svg.dart';
import 'types.dart';

/// A function. It returns a node, or a string or number to be one; null leaves
/// the call as it is.
typedef LessFunction = Object? Function(FunctionCaller call, Args args);

/// The arguments of a function, where those that were not given are null
/// (undefined in JavaScript, as is what is read from them).
extension type Args(List<Node> list) {
  int get length => list.length;

  Node? operator [](int i) => i < list.length ? list[i] : null;

  /// An argument that upstream reads [property] from without a check.
  Node require(int i, [String property = 'value']) => this[i] ?? jsUndefined(property);

  /// The value of an argument as a number, which is NaN when it has none.
  double number(int i) => switch (require(i).value) {
        final double value => value,
        final String value => jsToNumber(value),
        _ => double.nan,
      };
}

class FunctionRegistry {
  FunctionRegistry([this._base]);

  final FunctionRegistry? _base;
  Map<String, LessFunction>? _data;

  /// Functions whose arguments are not evaluated.
  Set<String>? _lazy;

  void add(String name, LessFunction function, {bool evalArgs = true}) {
    // precautionary case conversion, as later querying of
    // the registry by function-caller uses lower case as well.
    name = name.toLowerCase();
    (_data ??= {})[name] = function;
    if (!evalArgs) (_lazy ??= {}).add(name);
  }

  void addMultiple(Map<String, LessFunction> functions) => functions.forEach(add);

  ({LessFunction function, bool evalArgs})? find(String name) {
    FunctionRegistry? registry = this;
    while (registry != null) {
      final function = registry._data?[name];
      if (function != null) return (function: function, evalArgs: !(registry._lazy?.contains(name) ?? false));
      registry = registry._base;
    }
    return null;
  }

  /// A registry for a scope. Only plugins add functions to those (see the
  /// README), so the ones without functions are left out of the chain.
  FunctionRegistry inherit() => FunctionRegistry(_data == null && _base != null ? _base : this);
}

/// The functions of Less.
final FunctionRegistry globalFunctionRegistry = FunctionRegistry()
  ..add('isdefined', isDefined, evalArgs: false)
  ..add('if', ifFunction, evalArgs: false)
  ..add('boolean', boolean)
  ..add('default', (call, args) => DefaultFunc.eval())
  ..addMultiple(colorFunctions)
  ..addMultiple(colorBlendFunctions)
  ..add('data-uri', dataUri)
  ..addMultiple(listFunctions)
  ..addMultiple(mathFunctions)
  ..addMultiple(numberFunctions)
  ..addMultiple(stringFunctions)
  ..add('svg-gradient', svgGradient)
  ..addMultiple(typeFunctions)
  ..add('style', style)
  ..addMultiple(imageFunctions);
