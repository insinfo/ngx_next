// Port of less.js `lib/less/functions/list.js`. Apache License 2.0, see LICENSE.

import '../js.dart';
import '../less_error.dart';
import '../tree/anonymous.dart';
import '../tree/comment.dart';
import '../tree/declaration.dart';
import '../tree/detached_ruleset.dart';
import '../tree/dimension.dart';
import '../tree/expression.dart';
import '../tree/mixin_definition.dart';
import '../tree/node.dart';
import '../tree/quoted.dart';
import '../tree/ruleset.dart';
import '../tree/selector.dart';
import '../tree/value.dart';
import 'function_caller.dart';
import 'function_registry.dart';

List<Node> _items(Node node) {
  // handle non-array values as an array of length 1
  // return 'undefined' if index is invalid
  final value = node.value;
  return value is List<Node> ? value : [node];
}

Object? _range(FunctionCaller call, Args args) {
  final first = args.require(0);
  final end = args[1];
  final to = end ?? first;
  final from = end == null ? 1.0 : args.number(0);
  final step = args[2] == null ? 1.0 : args.number(2);
  final last = args.number(end == null ? 0 : 1);
  if (step <= 0 && from <= last) {
    // Upstream never ends.
    throw LessError(type: 'Argument', message: 'the step of a range must be positive');
  }
  final list = <Node>[];
  for (var i = from; i <= last; i += step) {
    list.add(Dimension(i, to is Dimension ? to.unit.clone() : null));
  }
  return Expression(list);
}

/// The value of a variable that is not a node: the name of a declaration, or
/// the value of a node that is not a list.
Node _raw(Object value) => Value([Anonymous(value)]);

Object? _each(FunctionCaller call, Args args) {
  final context = call.context;
  final list = args.require(0);
  List<Node> evalAll(List<Node> nodes) => [for (final node in nodes) node.eval(context)];

  final List<Node> iterator;
  final value = list.value;
  final ruleset = list is DetachedRuleset ? list.ruleset : null;
  if (value != null && value != '' && value != 0.0 && list is! Quoted) {
    iterator = switch (value) {
      final List<Node> nodes => evalAll(nodes),
      final Node node => [node.eval(context)],
      _ => [_raw(value)],
    };
  } else if (ruleset != null) {
    iterator = ruleset.eval(context).nodeRules ?? jsUndefined('length');
  } else if (list.nodeRules != null) {
    iterator = evalAll(list.nodeRules!);
  } else if (list is NodeArray) {
    iterator = evalAll(list.nodes);
  } else {
    iterator = [list.eval(context)];
  }

  String? valueName = '@value';
  String? keyName = '@key';
  String? indexName = '@index';

  final body = args.require(1, 'params');
  final Node? block;
  if (body is MixinDefinition) {
    String? parameter(int i) => i < body.params.length ? body.params[i].name : null;
    valueName = parameter(0);
    keyName = parameter(1);
    indexName = parameter(2);
    block = body.body;
  } else {
    block = body is DetachedRuleset ? body.ruleset : null;
  }

  Ruleset create(List<Node> rules) =>
      Ruleset([Selector(null)], rules, strictImports: (block as Ruleset).strictImports)..copyVisibility(block);

  final rules = <Node>[];
  for (var i = 0; i < iterator.length; i++) {
    final item = iterator[i];
    final Node key, value;
    if (item is Declaration) {
      final name = item.name;
      key = _raw(name is List<Node> ? name[0].value! : name);
      value = item.valueNode;
    } else {
      key = Dimension(i + 1);
      value = item;
    }
    if (item is Comment) continue;

    final newRules = [...(block ?? jsUndefined('rules')).nodeRules!];
    void declare(String? name, Node value) {
      if (name != null) newRules.add(Declaration(name, value, index: call.index, fileInfo: call.fileInfo));
    }

    declare(valueName, value);
    declare(indexName, Dimension(i + 1));
    declare(keyName, key);
    rules.add(create(newRules));
  }
  if (block == null) jsUndefined('strictImports');
  return create(rules).eval(context);
}

final Map<String, LessFunction> listFunctions = {
  '_SELF': (call, args) => args[0],
  '~': (call, args) => args.length == 1 ? args[0] : Value([...args.list]),
  'extract': (call, args) {
    // (1-based index)
    final index = args.number(1) - 1;
    final items = _items(args.require(0));
    return index >= 0 && index < items.length && index == index.truncateToDouble() ? items[index.toInt()] : null;
  },
  'length': (call, args) => Dimension(_items(args.require(0)).length.toDouble()),

  /// Creates a Less list of incremental values.
  /// Modeled after Lodash's range function, also exists natively in PHP
  'range': _range,
  'each': _each,
};
