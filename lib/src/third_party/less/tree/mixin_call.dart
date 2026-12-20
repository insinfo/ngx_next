// Port of less.js `lib/less/tree/mixin-call.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../functions/default.dart';
import '../less_error.dart';
import '../visitors/visitor.dart';
import 'mixin_definition.dart';
import 'node.dart';
import 'ruleset.dart';
import 'selector.dart';

/// An argument of a mixin call, or a parameter of a definition.
class MixinArg {
  MixinArg({this.name, this.value, this.variadic = false, this.expand = false});
  final String? name;
  final Node? value;
  final bool variadic;

  /// Whether the items of the value are the arguments (`@list...`).
  final bool expand;
}

class MixinCall extends Node {
  MixinCall(List<Node>? elements, List<MixinArg>? args, {int? index, FileInfo? fileInfo, this.important = false})
      : selector = Selector(elements),
        arguments = args ?? [] {
    ownIndex = index;
    ownFileInfo = fileInfo;
    selector.parent = this;
  }

  @override
  NodeType get type => NodeType.mixinCall;

  Selector selector;
  final List<MixinArg> arguments;
  final bool important;

  @override
  bool get allowRoot => true;

  @override
  void accept(TreeVisitor visitor) {
    selector = visitor.visit(selector) as Selector;
    if (arguments.isNotEmpty) visitor.visitArgs(arguments);
  }

  static const int _defFalseEitherCase = -1;
  static const int _defNone = 0;
  static const int _defTrue = 1;
  static const int _defFalse = 2;

  static int _calcDefGroup(Ruleset mixin, List<Ruleset> mixinPath, List<MixinArg> args, Context context) {
    bool matches({required bool isDefault}) {
      DefaultFunc.value = isDefault;
      for (final namespace in mixinPath) {
        if (!namespace.matchCondition(null, context)) return false;
      }
      return mixin.matchCondition(args, context);
    }

    final whenNot = matches(isDefault: false);
    final whenDefault = matches(isDefault: true);
    if (!whenNot && !whenDefault) return _defFalseEitherCase;
    if (whenNot == whenDefault) return _defNone;
    return whenDefault ? _defTrue : _defFalse;
  }

  /// Returns a [NodeArray].
  @override
  Node eval(Context context) {
    selector = selector.eval(context);

    final args = <MixinArg>[];
    for (final arg in arguments) {
      final value = arg.value!.eval(context);
      final items = value.value;
      if (arg.expand && items is List<Node>) {
        for (final item in items) {
          args.add(MixinArg(value: item));
        }
      } else if (value.type == NodeType.expression && items is List<Node> && items.isEmpty) {
        // an unset variadic holds no captured args; omit it so the callee
        // falls through to its own parameter defaults instead of receiving empty
      } else {
        args.add(MixinArg(name: arg.name, value: value));
      }
    }

    final rules = <Node>[];
    var match = false;
    var isOneFound = false;
    final candidates = <({Ruleset mixin, int group})>[];

    for (final frame in context.frames) {
      final mixins = frame.findMixins(selector, filter: (rule) => rule.matchArgs(null, context));
      if (mixins.isEmpty) continue;
      isOneFound = true;

      // To make `default()` function independent of definition order we have two "subpasses" here.
      // At first we evaluate each guard *twice* (with `default() == true` and `default() == false`),
      // and build candidate list with corresponding flags. Then, when we know all possible matches,
      // we make a final decision.
      for (final found in mixins) {
        final mixin = found.rule;
        if (mixin is! MixinDefinition && _isRecursive(mixin, context)) continue;
        if (mixin.matchArgs(args, context)) {
          final group = _calcDefGroup(mixin, found.path, args, context);
          if (group != _defFalseEitherCase) candidates.add((mixin: mixin, group: group));
          match = true;
        }
      }

      DefaultFunc.reset();

      final count = [0, 0, 0];
      for (final candidate in candidates) {
        count[candidate.group]++;
      }
      final int defaultResult;
      if (count[_defNone] > 0) {
        defaultResult = _defFalse;
      } else {
        defaultResult = _defTrue;
        if (count[_defTrue] + count[_defFalse] > 1) {
          throw LessError(
              type: 'Runtime',
              message: 'Ambiguous use of `default()` found when matching for `${_format(args)}`',
              index: index,
              filename: fileInfo.filename);
        }
      }

      for (final candidate in candidates) {
        if (candidate.group != _defNone && candidate.group != defaultResult) continue;
        try {
          final mixin = candidate.mixin;
          final MixinDefinition definition;
          if (mixin is MixinDefinition) {
            definition = mixin;
          } else {
            final original = mixin.originalRuleset ?? mixin;
            definition = MixinDefinition('', [], mixin.rules, null, variadic: false)
              ..copyVisibility(original)
              ..originalRuleset = original;
          }
          final newRules = definition.evalCall(context, args, important: important).rules!;
          if (blocksVisibility) {
            for (final rule in newRules) {
              rule.addVisibilityBlock();
            }
          }
          rules.addAll(newRules);
        } on LessError catch (e) {
          // Upstream copies the fields of the error, and with them it loses the
          // message when it is one of JavaScript's.
          throw LessError(
              type: e.type, message: e.message, index: index, filename: fileInfo.filename, hasLocation: e.hasLocation);
        } on StackOverflowError {
          throw LessError(message: 'Maximum call stack size exceeded', index: index, filename: fileInfo.filename);
        }
      }

      if (match) return NodeArray(rules);
    }

    throw isOneFound
        ? LessError(
            type: 'Runtime',
            message: 'No matching definition was found for `${_format(args)}`',
            index: index,
            filename: fileInfo.filename)
        : LessError(
            type: 'Name',
            message: '${selector.toCSS(Context()).trim()} is undefined',
            index: index,
            filename: fileInfo.filename);
  }

  static bool _isRecursive(Ruleset mixin, Context context) {
    for (final frame in context.frames) {
      if (identical(mixin, frame is Ruleset ? frame.originalRuleset ?? frame : frame)) return true;
    }
    return false;
  }

  String _format(List<MixinArg> args) {
    final list = [
      for (final arg in args)
        '${arg.name == null ? '' : '${arg.name}:'}${arg.value is NodeArray ? '???' : arg.value!.toCSS(Context())}'
    ];
    return '${selector.toCSS(Context()).trim()}(${list.join(', ')})';
  }
}
