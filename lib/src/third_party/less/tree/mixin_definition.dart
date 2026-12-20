// Port of less.js `lib/less/tree/mixin-definition.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../less_error.dart';
import '../visitors/visitor.dart';
import 'declaration.dart';
import 'detached_ruleset.dart';
import 'combinator.dart';
import 'element.dart';
import 'expression.dart';
import 'mixin_call.dart';
import 'node.dart';
import 'ruleset.dart';
import 'selector.dart';

class MixinDefinition extends Ruleset {
  MixinDefinition(String? name, this.params, List<Node>? rules, this.condition,
      {required this.variadic, this.frames, this.body})
      : name = name == null || name.isEmpty ? 'anonymous mixin' : name,
        super.bare([
          Selector([Element(Combinator(null), name ?? '')])
        ], rules);

  @override
  NodeType get type => NodeType.mixinDefinition;

  final String name;
  final List<MixinArg> params;
  Node? condition;
  final bool variadic;

  /// The frames around the definition, once it is evaluated.
  List<Node>? frames;

  /// The block of a detached ruleset with parameters, which is not a mixin:
  /// only the function `each` uses it. It has no [rules] then.
  final Ruleset? body;

  @override
  bool get evalFirst => true;

  @override
  void accept(TreeVisitor visitor) {
    if (params.isNotEmpty) visitor.visitArgs(params);
    if (rules != null) rules = visitor.visitArray(rules!);
    if (condition != null) condition = visitor.visit(condition);
  }

  /// The arguments, as the variables of a ruleset. [evaldArguments] gets their
  /// values, for `@arguments`.
  Ruleset _evalParams(Context context, Context mixinEnv, List<MixinArg>? args, List<Node?> evaldArguments) {
    final frame = Ruleset(null, null);
    var argsLength = 0;

    void setArgument(int i, Node value) {
      while (evaldArguments.length <= i) {
        evaldArguments.add(null);
      }
      evaldArguments[i] = value;
    }

    bool hasArgument(int i) => i < evaldArguments.length && evaldArguments[i] != null;

    final registry = mixinEnv.frames.isEmpty ? null : mixinEnv.frames[0].functionRegistry;
    if (registry != null) frame.functionRegistry = registry.inherit();
    mixinEnv = Context.eval(mixinEnv, [frame, ...mixinEnv.frames]);

    if (args != null) {
      args = [...args];
      argsLength = args.length;
      for (var i = 0; i < args.length; i++) {
        final arg = args[i];
        final name = arg.name;
        if (name == null) continue;
        var isNamedFound = false;
        for (var j = 0; j < params.length; j++) {
          if (!hasArgument(j) && name == params[j].name) {
            setArgument(j, arg.value!.eval(context));
            frame.prependRule(Declaration(name, arg.value!.eval(context)));
            isNamedFound = true;
            break;
          }
        }
        if (!isNamedFound) {
          throw LessError(type: 'Runtime', message: 'Named argument for ${this.name} $name not found');
        }
        args.removeAt(i--);
      }
    }

    // As upstream, the count is that of before the named arguments were taken.
    Node rest(int i) => i < args!.length ? args[i].value!.eval(context) : jsUndefined('value');

    var argIndex = 0;
    for (var i = 0; i < params.length; i++) {
      if (hasArgument(i)) continue;
      final param = params[i];
      final arg = args != null && argIndex < args.length ? args[argIndex] : null;
      final name = param.name;
      if (name != null) {
        if (param.variadic) {
          final varargs = [for (var j = argIndex; j < argsLength; j++) rest(j)];
          frame.prependRule(Declaration(name, Expression(varargs).eval(context)));
        } else {
          var value = arg?.value;
          if (value is NodeArray) {
            // This was a mixin call, pass in a detached ruleset of it's eval'd rules
            value = DetachedRuleset(Ruleset(null, value.nodes));
          } else if (value != null) {
            value = value.eval(context);
          } else if (param.value != null) {
            value = param.value!.eval(mixinEnv);
            frame.resetCache();
          } else {
            throw LessError(
                type: 'Runtime',
                message: 'wrong number of arguments for ${this.name} ($argsLength for ${params.length})');
          }
          frame.prependRule(Declaration(name, value));
          setArgument(i, value);
        }
      }
      if (param.variadic && args != null) {
        for (var j = argIndex; j < argsLength; j++) {
          setArgument(j, rest(j));
        }
      }
      argIndex++;
    }
    return frame;
  }

  @override
  MixinDefinition makeImportant() =>
      MixinDefinition(name, params, rules == null ? null : [for (final rule in rules!) rule.makeImportant()], condition,
          variadic: variadic, frames: frames, body: body);

  @override
  MixinDefinition eval(Context context) => MixinDefinition(name, params, rules, condition,
      variadic: variadic, frames: frames ?? [...context.frames], body: body);

  Ruleset evalCall(Context context, List<MixinArg> args, {required bool important}) {
    final arguments = <Node?>[];
    final frames = this.frames;
    final mixinFrames = frames == null ? context.frames : [...frames, ...context.frames];
    final frame = _evalParams(context, Context.eval(context, mixinFrames), args, arguments);

    frame
        .prependRule(Declaration('@arguments', Expression([for (final a in arguments) a ?? HoleNode()]).eval(context)));

    final ruleset = Ruleset(null, [...rules!])..originalRuleset = this;
    final result = ruleset.eval(Context.eval(context, [this, frame, ...mixinFrames]));
    return important ? result.makeImportant() : result;
  }

  @override
  bool matchCondition(List<MixinArg>? args, Context context) {
    final condition = this.condition;
    if (condition == null) return true;
    final frames = this.frames;
    return BoolNode.truthy(condition.eval(Context.eval(context, [
      // the parameter variables
      _evalParams(
          context, Context.eval(context, frames == null ? context.frames : [...frames, ...context.frames]), args, []),
      // the parent namespace/mixin frames
      ...?frames,
      // the current environment frames
      ...context.frames,
    ])));
  }

  @override
  bool matchArgs(List<MixinArg>? args, Context context) {
    final params = this.params;
    if (params.isEmpty) return args == null || args.isEmpty;

    final matched = List<MixinArg?>.filled(params.length, null);
    final positionalArgs = <MixinArg>[];
    if (args != null) {
      for (final arg in args) {
        if (arg.name == null) {
          positionalArgs.add(arg);
          continue;
        }
        var paramIndex = 0;
        while (paramIndex < params.length && (params[paramIndex].name != arg.name || matched[paramIndex] != null)) {
          paramIndex++;
        }
        if (paramIndex == params.length) return false;
        matched[paramIndex] = arg;
      }
    }

    var positionalIndex = 0;
    for (var i = 0; i < params.length; i++) {
      if (matched[i] != null) continue;
      if (params[i].variadic) {
        positionalIndex = positionalArgs.length;
        continue;
      }
      if (positionalIndex < positionalArgs.length) {
        matched[i] = positionalArgs[positionalIndex++];
      } else if (params[i].name == null || params[i].value == null) {
        return false;
      }
    }
    if (positionalIndex < positionalArgs.length) return false;

    // check patterns
    for (var i = 0; i < params.length; i++) {
      if (params[i].name == null && !params[i].variadic) {
        if (matched[i]!.value!.eval(context).toCSS(Context()) != params[i].value!.eval(context).toCSS(Context())) {
          return false;
        }
      }
    }
    return true;
  }
}
