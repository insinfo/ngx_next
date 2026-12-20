// Port of less.js `lib/less/tree/ruleset.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../functions/default.dart';
import '../functions/function_registry.dart';
import '../js.dart';
import '../parser/parser.dart';
import '../visitors/visitor.dart';
import 'anonymous.dart';
import 'atrule.dart';
import 'combinator.dart';
import 'comment.dart';
import 'debug_info.dart';
import 'declaration.dart';
import 'element.dart';
import 'extend.dart';
import 'import.dart';
import 'keyword.dart';
import 'mixin_call.dart';
import 'nested_at_rule.dart';
import 'node.dart';
import 'paren.dart';
import 'selector.dart';

class Ruleset extends Node {
  Ruleset(this.selectors, this.rules, {this.strictImports = false}) {
    setParents(selectors, this);
    setParents(rules, this);
  }

  /// Without being the parent of its nodes.
  Ruleset.bare(this.selectors, this.rules) : strictImports = false;

  @override
  NodeType get type => NodeType.ruleset;

  List<Selector>? selectors;
  List<Node>? rules;
  final bool strictImports;

  /// Whether it is written without a selector and a block.
  bool? root;

  /// Whether it is the root of the stylesheet.
  bool firstRoot = false;
  bool allowImports = false;

  @override
  FunctionRegistry? functionRegistry;
  Ruleset? originalRuleset;
  DebugInfo? debugInfo;

  /// The selectors joined to those of the rulesets around, by the visitors.
  List<List<Selector>>? paths;
  bool extendOnEveryPath = false;
  List<Extend> allExtends = const [];

  Map<String, List<MixinMatch>>? _lookups;
  Map<String, Declaration>? _variables;
  Map<String, List<Declaration>>? _properties;

  @override
  bool get allowRoot => true;

  @override
  bool get isRulesetLike => true;

  @override
  List<Node>? get nodeRules => rules;

  @override
  void accept(TreeVisitor visitor) {
    if (paths != null) {
      visitor.visitPaths(paths!);
    } else if (selectors != null) {
      selectors = visitor.visitArray(selectors!);
    }
    if (rules != null && rules!.isNotEmpty) rules = visitor.visitArray(rules!);
  }

  @override
  Ruleset eval(Context context) {
    List<Selector>? selectors;
    var hasOnePassingSelector = false;

    final ownSelectors = this.selectors;
    if (ownSelectors != null && ownSelectors.isNotEmpty) {
      var hasVariable = false;
      DefaultFunc.isError = true;
      selectors = [];
      for (final own in ownSelectors) {
        final selector = own.eval(context);
        hasVariable = hasVariable || selector.elements.any((e) => e is Element && e.isVariable);
        selectors.add(selector);
        if (selector.evaldCondition) hasOnePassingSelector = true;
      }

      if (hasVariable) {
        final text = [for (final selector in selectors) selector.toCSS(context)].join(',');
        final parsed = Parser.node(selectors[0].fileInfo, selectors[0].index).parseSelectors(text);
        if (parsed != null) selectors = parsed;
      }
      DefaultFunc.reset();
    } else {
      hasOnePassingSelector = true;
    }

    final List<Node>? rules = this.rules == null ? null : [...this.rules!];
    final ruleset = Ruleset(selectors, rules, strictImports: strictImports)
      ..copyVisibility(this)
      ..originalRuleset = this
      ..root = root
      ..firstRoot = firstRoot
      ..allowImports = allowImports
      ..debugInfo = debugInfo;

    if (!hasOnePassingSelector) (rules ?? jsTypeError("Cannot set properties of null (setting 'length')")).clear();

    // inherit a function registry from the frames stack when possible;
    // otherwise from the global registry
    final frames = context.frames;
    FunctionRegistry? foundRegistry;
    for (final frame in frames) {
      foundRegistry = frame.functionRegistry;
      if (foundRegistry != null) break;
    }
    ruleset.functionRegistry = (foundRegistry ?? globalFunctionRegistry).inherit();

    // push the current ruleset to the frames stack
    frames.insert(0, ruleset);

    // Evaluate imports
    if (ruleset.root == true || ruleset.allowImports || !strictImports) ruleset.evalImports(context);

    // Store the frames around mixin definitions,
    // so they can be evaluated like closures when the time comes.
    final ruleNodes = ruleset.rules ?? jsTypeError("Cannot read properties of null (reading '0')");
    for (var i = 0; i < ruleNodes.length; i++) {
      if (ruleNodes[i].evalFirst) ruleNodes[i] = ruleNodes[i].eval(context);
    }

    final mediaBlockCount = context.mediaBlocks?.length ?? 0;

    // Evaluate mixin calls.
    for (var i = 0; i < ruleNodes.length; i++) {
      final rule = ruleNodes[i];
      final List<Node> called;
      if (rule.type == NodeType.mixinCall) {
        called = [
          for (final r in (rule.eval(context) as NodeArray).nodes)
            // do not pollute the scope if the variable is
            // already there. consider returning false here
            // but we need a way to "return" variable from mixins
            if (r is! Declaration || !r.variable || ruleset.findVariable(r.name as String) == null) r
        ];
      } else if (rule.type == NodeType.variableCall) {
        called = [
          for (final r in rule.eval(context).nodeRules ?? jsUndefined('filter'))
            // do not pollute the scope at all
            if (r is! Declaration || !r.variable) r
        ];
      } else {
        continue;
      }
      ruleNodes.replaceRange(i, i + 1, called);
      i += called.length - 1;
      ruleset.resetCache();
    }

    // Evaluate everything else
    for (var i = 0; i < ruleNodes.length; i++) {
      final rule = ruleNodes[i];
      if (!rule.evalFirst) ruleNodes[i] = rule.eval(context);
    }

    // Evaluate everything else
    for (var i = 0; i < ruleNodes.length; i++) {
      final rule = ruleNodes[i];
      // for rulesets, check if it is a css guard and can be removed
      if (rule is Ruleset && rule.selectors != null && rule.selectors!.length == 1) {
        // check if it can be folded in (e.g. & where)
        if (rule.selectors![0].isJustParentSelector) {
          final folded = [
            for (final subRule in rule.rules!)
              if (subRule is! Declaration || !subRule.variable) subRule
          ];
          for (final subRule in rule.rules!) {
            subRule.copyVisibility(rule);
          }
          ruleNodes.replaceRange(i, i + 1, folded);
          i += folded.length - 1;
        }
      }
    }

    // Pop the stack
    frames.removeAt(0);

    final mediaBlocks = context.mediaBlocks;
    if (mediaBlocks != null) {
      for (var i = mediaBlockCount; i < mediaBlocks.length; i++) {
        (mediaBlocks[i] as NestableAtRule).bubbleSelectors(selectors);
      }
    }
    return ruleset;
  }

  void evalImports(Context context) {
    final rules = this.rules;
    if (rules == null) return;
    for (var i = 0; i < rules.length; i++) {
      if (rules[i].type != NodeType.import) continue;
      final imported = rules[i].eval(context);
      if (imported is NodeArray) {
        rules.replaceRange(i, i + 1, imported.nodes);
        i += imported.nodes.length - 1;
      } else {
        rules[i] = imported;
      }
      resetCache();
    }
  }

  @override
  Ruleset makeImportant() =>
      Ruleset(selectors, [for (final rule in rules!) rule.makeImportant()], strictImports: strictImports)
        ..copyVisibility(this);

  bool matchArgs(List<MixinArg>? args, Context context) => args == null || args.isEmpty;

  /// lets you call a css selector with a guard
  bool matchCondition(List<MixinArg>? args, Context context) {
    final lastSelector = selectors!.last;
    if (!lastSelector.evaldCondition) return false;
    final condition = lastSelector.condition;
    return condition == null || BoolNode.truthy(condition.eval(Context.eval(context, context.frames)));
  }

  void resetCache() {
    _variables = null;
    _properties = null;
    _lookups = null;
  }

  Map<String, Declaration> get variables {
    final cached = _variables;
    if (cached != null) return cached;
    final result = <String, Declaration>{};
    final rules = this.rules;
    if (rules != null) {
      for (final r in rules) {
        if (r is Declaration) {
          if (r.variable) result[jsString(r.name)] = r;
        } else if (r is Import) {
          // when evaluating variables in an import statement, imports have not been eval'd
          // so we need to go inside import statements.
          // guard against root being a string (in the case of inlined less)
          final root = r.root;
          if (root is Ruleset) {
            for (final name in root.variables.keys) {
              result[name] = root.findVariable(name)!;
            }
          }
        }
      }
    }
    return _variables = result;
  }

  Map<String, List<Declaration>> get properties {
    final cached = _properties;
    if (cached != null) return cached;
    final result = <String, List<Declaration>>{};
    final rules = this.rules;
    if (rules != null) {
      for (final r in rules) {
        if (r is Declaration && !r.variable) {
          final name = r.name;
          final text =
              name is List<Node> && name.length == 1 && name[0] is Keyword ? name[0].value as String : jsString(name);
          // Properties don't overwrite as they can merge
          (result['\$$text'] ??= []).add(r);
        }
      }
    }
    return _properties = result;
  }

  @override
  Declaration? findVariable(String name) {
    final declaration = variables[name];
    return declaration == null ? null : _parseValue(declaration);
  }

  @override
  List<Declaration>? findProperty(String name) {
    final declarations = properties[name];
    return declarations == null ? null : [for (final declaration in declarations) _parseValue(declaration)];
  }

  Declaration? lastDeclaration() {
    for (final rule in rules!.reversed) {
      if (rule is Declaration) return _parseValue(rule);
    }
    return null;
  }

  static Declaration _parseValue(Declaration declaration) {
    final value = declaration.value;
    if (value is Anonymous && !value.preventReparse && !declaration.parsed) {
      final text = value.value;
      if (text is String) {
        final result = Parser.node(declaration.fileInfo, value.index).parseValue(text);
        if (result != null) {
          declaration.value = result.value ?? MissingNode();
          declaration.important = result.important ?? '';
        }
      }
      declaration.parsed = true;
    }
    return declaration;
  }

  void prependRule(Node rule) {
    final rules = this.rules;
    if (rules != null) {
      rules.insert(0, rule);
    } else {
      this.rules = [rule];
    }
    rule.parent = this;
  }

  @override
  List<MixinMatch> findMixins(Selector selector, {Ruleset? self, bool Function(Ruleset rule)? filter}) {
    self ??= this;
    final key = selector.toCSS(Context());
    final cached = _lookups?[key];
    if (cached != null) return cached;

    final found = <MixinMatch>[];
    final nodes = rules;
    if (nodes != null) {
      for (final rule in nodes) {
        if (rule is! Ruleset || identical(rule, self)) continue;
        for (final other in rule.selectors ?? const <Selector>[]) {
          final match = selector.match(other);
          if (match == 0) continue;
          if (selector.elements.length > match) {
            if (filter == null || filter(rule)) {
              final nested = rule.findMixins(Selector(selector.elements.sublist(match)), self: self, filter: filter);
              for (final mixin in nested) {
                mixin.path.add(rule);
              }
              found.addAll(nested);
            }
          } else {
            found.add(MixinMatch(rule, []));
          }
          break;
        }
      }
    }
    return (_lookups ??= {})[key] = found;
  }

  @override
  void genCSS(Context context, CssOutput output) {
    final isRoot = root == true;
    if (!isRoot) context.tabLevel++;

    final compress = context.compress;
    final tabRuleStr = compress ? '' : '  ' * context.tabLevel;
    final tabSetStr = compress || context.tabLevel == 0 ? '' : '  ' * (context.tabLevel - 1);

    final rules = this.rules!;
    // The @charset and the imports go before the other rules.
    var ruleNodes = rules;
    if (rules.any((rule) => rule is Import || rule is AtRule)) {
      ruleNodes = [];
      var charsetNodeIndex = 0;
      var importNodeIndex = 0;
      for (var i = 0; i < rules.length; i++) {
        final rule = rules[i];
        if (rule is Comment) {
          if (importNodeIndex == i) importNodeIndex++;
          ruleNodes.add(rule);
        } else if (rule is AtRule && rule.isCharset) {
          ruleNodes.insert(charsetNodeIndex++, rule);
          importNodeIndex++;
        } else if (rule is Import) {
          ruleNodes.insert(importNodeIndex++, rule);
        } else {
          ruleNodes.add(rule);
        }
      }
    }

    // If this is the root node, we don't render
    // a selector, or {}.
    if (!isRoot) {
      final debugInfo = getDebugInfo(context, this.debugInfo, tabSetStr);
      if (debugInfo.isNotEmpty) {
        output.add(debugInfo);
        output.add(tabSetStr);
      }

      final paths = this.paths ?? jsUndefined('length');
      final separator = compress ? ',' : ',\n$tabSetStr';
      for (var i = 0; i < paths.length; i++) {
        final path = paths[i];
        if (path.isEmpty) continue;
        if (i > 0) output.add(separator);

        context.firstSelector = true;
        path[0].genCSS(context, output);
        context.firstSelector = false;
        for (var j = 1; j < path.length; j++) {
          path[j].genCSS(context, output);
        }
      }
      output.add((compress ? '{' : ' {\n') + tabRuleStr);
    }

    // Compile rules and rulesets
    for (var i = 0; i < ruleNodes.length; i++) {
      final rule = ruleNodes[i];
      if (i + 1 == ruleNodes.length) context.lastRule = true;

      final currentLastRule = context.lastRule;
      if (rule.isRulesetLike) context.lastRule = false;
      rule.genCSS(context, output);
      context.lastRule = currentLastRule;

      if (!context.lastRule && rule.isVisible) {
        output.add(compress ? '' : '\n$tabRuleStr');
      } else {
        context.lastRule = false;
      }
    }

    if (!isRoot) {
      output.add(compress ? '}' : '\n$tabSetStr}');
      context.tabLevel--;
    }

    if (!output.isEmpty && !compress && firstRoot) output.add('\n');
  }

  void joinSelectors(List<List<Selector>> paths, List<List<Selector>> context, List<Selector> selectors) {
    for (final selector in selectors) {
      _joinSelector(paths, context, selector);
    }
  }

  static void _joinSelector(List<List<Selector>> paths, List<List<Selector>> context, Selector selector) {
    var newPaths = <List<Selector>>[];
    final hadParentSelector = _replaceParentSelector(newPaths, context, selector);
    if (!hadParentSelector) {
      newPaths = context.isEmpty
          ? [
              [selector]
            ]
          : [
              for (final path in context)
                [
                  for (final from in path)
                    from.createDerived(from.elements, extendList: from.extendList, evaldCondition: from.evaldCondition)
                      ..copyVisibility(selector),
                  selector,
                ],
            ];
    }
    paths.addAll(newPaths);
  }

  static Element _elementLike(Combinator combinator, Object value, Element original) => Element(combinator, value,
      isVariable: original.isVariable, index: original.ownIndex, fileInfo: original.ownFileInfo);

  static Paren _createParenthesis(List<Node> elementsToPak, Element originalElement) {
    if (elementsToPak.isEmpty) jsUndefined('toCSS');
    return Paren(Selector([
      for (final element in elementsToPak) _elementLike(Combinator(null), element, originalElement),
    ]));
  }

  static Selector _createSelector(Node containedElement, Element originalElement) =>
      Selector([_elementLike(Combinator(null), containedElement, originalElement)]);

  /// Puts together beginningPath and the parent selectors at addPath.
  static List<Selector> _addReplacementIntoPath(
      List<Selector> beginningPath, List<Selector> addPath, Element replacedElement, Selector originalSelector) {
    // our new selector path
    var newSelectorPath = <Selector>[];

    // construct the joined selector - if & is the first thing this will be empty,
    // if not newJoinedSelector will be the last set of elements in the selector
    final Selector newJoinedSelector;
    if (beginningPath.isNotEmpty) {
      newSelectorPath = beginningPath.sublist(0, beginningPath.length - 1);
      newJoinedSelector = originalSelector.createDerived([...beginningPath.last.elements]);
    } else {
      newJoinedSelector = originalSelector.createDerived([]);
    }

    if (addPath.isNotEmpty) {
      // /deep/ is a CSS4 selector - (removed, so should deprecate)
      // that is valid without anything in front of it
      // so if the & does not have a combinator that is "" or " " then
      // and there is a combinator on the parent, then grab that.
      // this also allows + a { & .b { .a & { ... though not sure why you would want to do that
      var combinator = replacedElement.combinator;
      final parentEl = addPath[0].elements[0] as Element;
      if (combinator.emptyOrWhitespace && !parentEl.combinator.emptyOrWhitespace) {
        combinator = parentEl.combinator;
      }
      // join the elements so far with the first part of the parent
      newJoinedSelector.elements
        ..add(_elementLike(combinator, parentEl.value!, replacedElement))
        ..addAll(addPath[0].elements.skip(1));
    }

    // now add the joined selector - but only if it is not empty
    if (newJoinedSelector.elements.isNotEmpty) newSelectorPath.add(newJoinedSelector);

    // put together the parent selectors after the join (e.g. the rest of the parent)
    for (final selector in addPath.skip(1)) {
      newSelectorPath.add(selector.createDerived(selector.elements, extendList: const []));
    }
    return newSelectorPath;
  }

  static void _mergeElementsOnToSelectors(List<Node> elements, List<List<Selector>> selectors) {
    if (elements.isEmpty) return;
    if (selectors.isEmpty) {
      selectors.add([Selector(elements)]);
      return;
    }
    for (final sel in selectors) {
      // if the previous thing in sel is a parent this needs to join on to it
      if (sel.isNotEmpty) {
        sel.last = sel.last.createDerived([...sel.last.elements, ...elements]);
      } else {
        sel.add(Selector(elements));
      }
    }
  }

  /// replace all parent selectors inside `inSelector` by content of `context` array
  /// resulting selectors are returned inside `paths` array
  /// returns true if `inSelector` contained at least one parent selector
  static bool _replaceParentSelector(List<List<Selector>> paths, List<List<Selector>> context, Selector inSelector) {
    // The paths are [[Selector]]
    // The first list is a list of comma separated selectors
    // The inner list is a list of inheritance separated selectors
    // e.g.
    // .a, .b {
    //   .c {
    //   }
    // }
    // == [[.a] [.c]] [[.b] [.c]]
    //
    var hadParentSelector = false;

    // the elements from the current selector so far
    var currentElements = <Node>[];
    // the current list of new selectors to add to the path.
    // We will build it up. We initiate it with one empty selector as we "multiply" the new selectors
    // by the parents
    var newSelectors = <List<Selector>>[[]];

    for (final el in inSelector.elements) {
      // non parent reference elements just get added
      if (el is! Element || el.value != '&') {
        final value = el.value;
        final nested = value is Paren ? value.value : null;
        if (el is! Element || nested is! Selector) {
          currentElements.add(el);
          continue;
        }
        // merge the current list of non parent selector elements
        // on to the current list of selectors to add
        _mergeElementsOnToSelectors(currentElements, newSelectors);

        final replacements = <Selector>[];
        // Check if this is a comma-separated selector list inside the paren
        // e.g. :not(&.a, &.b) produces Selector([Selector, Anonymous(','), Selector])
        if (nested.elements.any((e) => e is Selector)) {
          // Process each sub-selector individually
          final resolvedElements = <Node>[];
          for (final subEl in nested.elements) {
            if (subEl is! Selector) {
              resolvedElements.add(subEl);
              continue;
            }
            final subPaths = <List<Selector>>[];
            final replaced = _replaceParentSelector(subPaths, context, subEl);
            hadParentSelector = hadParentSelector || replaced;
            resolvedElements.add(subPaths.isNotEmpty && subPaths[0].isNotEmpty ? subPaths[0][0] : subEl);
          }
          replacements.add(_createSelector(_createParenthesis([Selector(resolvedElements)], el), el));
        } else {
          final nestedPaths = <List<Selector>>[];
          final replaced = _replaceParentSelector(nestedPaths, context, nested);
          hadParentSelector = hadParentSelector || replaced;
          // the nestedPaths array should have only one member - replaceParentSelector does not multiply selectors
          for (final path in nestedPaths) {
            replacements.add(_createSelector(_createParenthesis(path, el), el));
          }
        }
        newSelectors = [
          for (final replacement in replacements)
            for (final path in newSelectors) _addReplacementIntoPath(path, [replacement], el, inSelector),
        ];
        currentElements = [];
      } else {
        hadParentSelector = true;
        // merge the current list of non parent selector elements
        // on to the current list of selectors to add
        _mergeElementsOnToSelectors(currentElements, newSelectors);

        // the new list of selectors to add
        final selectorsMultiplied = <List<Selector>>[];
        // loop through our current selectors
        for (final sel in newSelectors) {
          // if we don't have any parent paths, the & might be in a mixin so that it can be used
          // whether there are parents or not
          if (context.isEmpty) {
            // the combinator used on el should now be applied to the next element instead so that
            // it is not lost
            if (sel.isNotEmpty) sel[0].elements.add(_elementLike(el.combinator, '', el));
            selectorsMultiplied.add(sel);
          } else {
            // and the parent selectors
            for (final parent in context) {
              // We need to put the current selectors
              // then join the last selector's elements on to the parents selectors
              selectorsMultiplied.add(_addReplacementIntoPath(sel, parent, el, inSelector));
            }
          }
        }

        // our new selectors has been multiplied, so reset the state
        newSelectors = selectorsMultiplied;
        currentElements = [];
      }
    }

    // if we have any elements left over (e.g. .a& .b == .b)
    // add them on to all the current selectors
    _mergeElementsOnToSelectors(currentElements, newSelectors);

    for (final path in newSelectors) {
      if (path.isEmpty) continue;
      paths.add(path);
      path.last = path.last.createDerived(path.last.elements, extendList: inSelector.extendList);
    }
    return hadParentSelector;
  }
}
