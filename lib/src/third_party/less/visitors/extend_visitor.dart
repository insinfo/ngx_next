// Port of less.js `lib/less/visitors/extend-visitor.js`. Apache License 2.0, see
// LICENSE.

import '../contexts.dart';
import '../less_error.dart';
import '../logger.dart';
import '../tree/atrule.dart';
import '../tree/attribute.dart';
import '../tree/combinator.dart';
import '../tree/element.dart';
import '../tree/extend.dart';
import '../tree/node.dart';
import '../tree/ruleset.dart';
import '../tree/selector.dart';
import 'visitor.dart';

class _ExtendFinderVisitor extends Visitor {
  final List<List<Extend>> _allExtendsStack = [[]];
  bool foundExtends = false;

  void run(Ruleset root) {
    visit(root);
    root.allExtends = _allExtendsStack[0];
  }

  @override
  Node? enter(Node node) {
    switch (node.type) {
      case NodeType.declaration:
      case NodeType.mixinDefinition:
        visitDeeper = false;
      case NodeType.ruleset:
        _visitRuleset(node as Ruleset);
      case NodeType.media:
      case NodeType.atRule:
        _allExtendsStack.add((node as AtRule).allExtends = []);
      default:
    }
    return node;
  }

  @override
  void leave(Node? node, NodeType type) {
    if (type == NodeType.media || type == NodeType.atRule) _allExtendsStack.removeLast();
  }

  void _visitRuleset(Ruleset ruleset) {
    if (ruleset.root == true) return;

    // get &:extend(.a); rules which apply to all selectors in this ruleset
    final allSelectorsExtendList = <Extend>[];
    final rules = ruleset.rules;
    if (rules != null) {
      for (final rule in rules) {
        if (rule is Extend) {
          allSelectorsExtendList.add(rule);
          ruleset.extendOnEveryPath = true;
        }
      }
    }

    // now find every selector and apply the extends that apply to all extends
    // and the ones which apply to an individual extend
    for (final selectorPath in ruleset.paths!) {
      final own = selectorPath.last.extendList;
      if (own == null && allSelectorsExtendList.isEmpty) continue;
      var isFirst = true;
      for (final original in [...?own, ...allSelectorsExtendList]) {
        foundExtends = true;
        final extend = original.clone()
          ..findSelfSelectors(selectorPath)
          ..ruleset = ruleset
          ..firstExtendOnThisSelectorPath = isFirst;
        isFirst = false;
        _allExtendsStack.last.add(extend);
      }
    }
  }
}

/// Where the selector of an extend is in a path of selectors.
class _Match {
  _Match(this.pathIndex, this.index, this.initialCombinator);

  final int pathIndex;

  /// The index of the first element.
  final int index;
  final Combinator initialCombinator;
  int matched = 0;
  int endPathIndex = 0;

  /// The index after the end of the match.
  int endPathElementIndex = 0;
}

/// Adds to the rulesets the selectors that extend theirs.
class ExtendVisitor extends Visitor {
  ExtendVisitor(this._logger);

  final LessLogger? _logger;
  final Set<String> _extendIndices = {};
  late final List<List<Extend>> _allExtendsStack;

  void run(Ruleset root) {
    final extendFinder = _ExtendFinderVisitor()..run(root);
    if (!extendFinder.foundExtends) return;
    root.allExtends = [...root.allExtends, ..._doExtendChaining(root.allExtends, root.allExtends)];
    _allExtendsStack = [root.allExtends];
    visit(root);
    _checkExtendsForNonMatched(root.allExtends);
  }

  void _checkExtendsForNonMatched(List<Extend> extendList) {
    final logger = _logger;
    if (logger == null) return;
    for (final extend in extendList) {
      if (extend.hasFoundMatches || extend.parentIds.length != 1) continue;
      var selector = '_unknown_';
      try {
        selector = extend.selector.toCSS(Context());
      } on LessError {
        // Upstream ignores it too.
      }
      if (_extendIndices.add('${extend.index} $selector')) {
        logger.warn("WARNING: extend '$selector' has no matches");
      }
    }
  }

  List<Extend> _doExtendChaining(List<Extend> extendsList, List<Extend> extendsListTarget, [int iterationCount = 0]) {
    //
    // chaining is different from normal extension.. if we extend an extend then we are not just copying, altering
    // and pasting the selector we would do normally, but we are also adding an extend with the same target selector
    // this means this new extend can then go and alter other extends
    //
    // this method deals with all the chaining work - without it, extend is flat and doesn't work on other extend selectors
    // this is also the most expensive.. and a match on one selector can cause an extension of a selector we had already
    // processed if we look at each selector at a time, as is done in visitRuleset

    final extendsToAdd = <Extend>[];

    // loop through comparing every extend with every target extend.
    // a target extend is the one on the ruleset we are looking at copy/edit/pasting in place
    // e.g.  .a:extend(.b) {}  and .b:extend(.c) {} then the first extend extends the second one
    // and the second is the target.
    // the separation into two lists allows us to process a subset of chains with a bigger set, as is the
    // case when processing media queries
    for (var extendIndex = 0; extendIndex < extendsList.length; extendIndex++) {
      final extend = extendsList[extendIndex];
      for (var targetIndex = 0; targetIndex < extendsListTarget.length; targetIndex++) {
        final targetExtend = extendsListTarget[targetIndex];

        // look for circular references
        if (extend.parentIds.contains(targetExtend.objectId)) continue;

        // find a match in the target extends self selector (the bit before :extend)
        final selectorPath = [targetExtend.selfSelectors[0]];
        final matches = _findMatch(extend, selectorPath);
        if (matches.isEmpty) continue;

        extend.hasFoundMatches = true;

        // we found a match, so for each self selector..
        for (final selfSelector in extend.selfSelectors) {
          // process the extend as usual
          final newSelector = _extendSelector(matches, selectorPath, selfSelector, isVisible: extend.isVisible);

          // but now we create a new extend from it
          final newExtend =
              Extend(targetExtend.selector, targetExtend.option, index: 0, fileInfo: targetExtend.fileInfo)
                ..copyVisibility(targetExtend)
                ..selfSelectors = newSelector;

          // add the extend onto the list of extends for that selector
          newSelector.last.extendList = [newExtend];

          // record that we need to add it.
          extendsToAdd.add(newExtend);
          newExtend.ruleset = targetExtend.ruleset;

          // remember its parents for circular references
          newExtend.parentIds = [...newExtend.parentIds, ...targetExtend.parentIds, ...extend.parentIds];

          // only process the selector once.. if we have :extend(.a,.b) then multiple
          // extends will look at the same selector path, so when extending
          // we know that any others will be duplicates in terms of what is added to the css
          if (targetExtend.firstExtendOnThisSelectorPath) {
            newExtend.firstExtendOnThisSelectorPath = true;
            targetExtend.ruleset.paths!.add(newSelector);
          }
        }
      }
    }

    if (extendsToAdd.isEmpty) return extendsToAdd;

    // try to detect circular references to stop a stack overflow.
    // may no longer be needed.
    if (iterationCount > 100) {
      var selectorOne = '{unable to calculate}';
      var selectorTwo = '{unable to calculate}';
      try {
        selectorOne = extendsToAdd[0].selfSelectors[0].toCSS(Context());
        selectorTwo = extendsToAdd[0].selector.toCSS(Context());
      } on LessError {
        // Upstream ignores it too.
      }
      throw LessError(
          message: 'extend circular reference detected. One of the circular extends is currently:'
              '$selectorOne:extend($selectorTwo)');
    }

    // now process the new extends on the existing rules so that we can handle a extending b extending c extending
    // d extending e...
    return [...extendsToAdd, ..._doExtendChaining(extendsToAdd, extendsListTarget, iterationCount + 1)];
  }

  @override
  Node? enter(Node node) {
    switch (node.type) {
      case NodeType.declaration:
      case NodeType.mixinDefinition:
      case NodeType.selector:
        visitDeeper = false;
      case NodeType.ruleset:
        _visitRuleset(node as Ruleset);
      case NodeType.media:
      case NodeType.atRule:
        final own = (node as AtRule).allExtends;
        final all = [...own, ..._allExtendsStack.last];
        _allExtendsStack.add([...all, ..._doExtendChaining(all, own)]);
      default:
    }
    return node;
  }

  @override
  void leave(Node? node, NodeType type) {
    if (type == NodeType.media || type == NodeType.atRule) _allExtendsStack.removeLast();
  }

  void _visitRuleset(Ruleset ruleset) {
    if (ruleset.root == true) return;

    // extending extends happens initially, before the main pass
    if (ruleset.extendOnEveryPath) return;

    final allExtends = _allExtendsStack.last;
    final selectorsToAdd = <List<Selector>>[];
    final paths = ruleset.paths!;

    // look at each selector path in the ruleset, find any extend matches and then copy, find and replace
    for (final extend in allExtends) {
      for (final selectorPath in paths) {
        final extendList = selectorPath.last.extendList;
        if (extendList != null && extendList.isNotEmpty) continue;

        final matches = _findMatch(extend, selectorPath);
        if (matches.isEmpty) continue;
        extend.hasFoundMatches = true;
        for (final selfSelector in extend.selfSelectors) {
          selectorsToAdd.add(_extendSelector(matches, selectorPath, selfSelector, isVisible: extend.isVisible));
        }
      }
    }
    if (selectorsToAdd.isNotEmpty) ruleset.paths = [...paths, ...selectorsToAdd];
  }

  /// look through the haystack selector path to try and find the needle - extend.selector
  /// returns an array of selector matches that can then be replaced
  static List<_Match> _findMatch(Extend extend, List<Selector> haystackSelectorPath) {
    final needleElements = extend.selector.elements;
    final allowBefore = extend.allowBefore;
    final allowAfter = extend.allowAfter;

    // Without elements before, the first one decides.
    if (!allowBefore) {
      final first = haystackSelectorPath[0].elements;
      if (first.isNotEmpty && !_isElementValuesEqual(needleElements[0].value, first[0].value)) return const [];
    }

    final potentialMatches = <_Match>[];
    final matches = <_Match>[];

    // loop through the haystack elements
    for (var selectorIndex = 0; selectorIndex < haystackSelectorPath.length; selectorIndex++) {
      final haystackSelector = haystackSelectorPath[selectorIndex];
      final elements = haystackSelector.elements;
      for (var elementIndex = 0; elementIndex < elements.length; elementIndex++) {
        final haystackElement = elements[elementIndex];

        // if we allow elements before our match we can add a potential match every time. otherwise only at the first element.
        if (allowBefore || (selectorIndex == 0 && elementIndex == 0)) {
          potentialMatches.add(_Match(selectorIndex, elementIndex, haystackSelector.combinatorAt(elementIndex)));
        }

        for (var i = 0; i < potentialMatches.length; i++) {
          final potentialMatch = potentialMatches[i];

          // selectors add " " onto the first element. When we use & it joins the selectors together, but if we don't
          // then each selector in haystackSelectorPath has a space before it added in the toCSS phase. so we need to
          // work out what the resulting combinator will be
          var targetCombinator = haystackSelector.combinatorAt(elementIndex).text;
          if (targetCombinator.isEmpty && elementIndex == 0) targetCombinator = ' ';

          // if we don't match, remove our match to indicate failure
          final matched = potentialMatch.matched;
          var isMatch = _isElementValuesEqual(needleElements[matched].value, haystackElement.value) &&
              (matched == 0 || extend.selector.combinatorAt(matched).text == targetCombinator);
          var isFinished = false;
          if (isMatch) {
            potentialMatch.matched++;
            // if we are still valid and have finished, test whether we have elements after and whether these are allowed
            isFinished = potentialMatch.matched == needleElements.length;
            if (isFinished &&
                !allowAfter &&
                (elementIndex + 1 < elements.length || selectorIndex + 1 < haystackSelectorPath.length)) {
              isMatch = false;
            }
          }

          if (!isMatch) {
            potentialMatches.removeAt(i--);
          } else if (isFinished) {
            potentialMatch
              ..endPathIndex = selectorIndex
              ..endPathElementIndex = elementIndex + 1;
            potentialMatches.clear(); // we don't allow matches to overlap, so start matching again
            matches.add(potentialMatch);
          }
        }
      }
    }
    return matches;
  }

  static bool _isElementValuesEqual(Object? value1, Object? value2) {
    if (value1 is String || value2 is String) return value1 == value2;
    if (value1 is Attribute) {
      if (value2 is! Attribute || value1.op != value2.op || value1.key != value2.key) return false;
      final a = value1.value, b = value2.value;
      if (a == null || b == null) return a == b;
      return (a is Node ? a.value ?? a : a) == (b is Node ? b.value ?? b : b);
    }
    final inner1 = (value1 as Node?)?.value;
    final inner2 = (value2 as Node?)?.value;
    if (inner1 is! Selector || inner2 is! Selector) return false;
    if (inner1.elements.length != inner2.elements.length) return false;
    for (var i = 0; i < inner1.elements.length; i++) {
      final combinator1 = inner1.combinatorAt(i).text, combinator2 = inner2.combinatorAt(i).text;
      if (combinator1 != combinator2) {
        if (i != 0 || (combinator1.isEmpty ? ' ' : combinator1) != (combinator2.isEmpty ? ' ' : combinator2)) {
          return false;
        }
      }
      if (!_isElementValuesEqual(inner1.elements[i].value, inner2.elements[i].value)) return false;
    }
    return true;
  }

  static List<Selector> _extendSelector(List<_Match> matches, List<Selector> selectorPath, Selector replacementSelector,
      {required bool isVisible}) {
    // for a set of matches, replace each match with the replacement selector
    var currentSelectorPathIndex = 0;
    var currentSelectorPathElementIndex = 0;
    final path = <Selector>[];

    /// Adds what is left of the current selector to the last one of the path.
    void addRest() {
      path.last.elements = [
        ...path.last.elements,
        ...selectorPath[currentSelectorPathIndex].elements.skip(currentSelectorPathElementIndex),
      ];
    }

    for (var matchIndex = 0; matchIndex < matches.length; matchIndex++) {
      final match = matches[matchIndex];
      final selector = selectorPath[match.pathIndex];
      final first = replacementSelector.elements[0] as Element;
      final firstElement = Element(match.initialCombinator, first.value,
          isVariable: first.isVariable, index: first.index, fileInfo: first.fileInfo);

      if (match.pathIndex > currentSelectorPathIndex && currentSelectorPathElementIndex > 0) {
        addRest();
        currentSelectorPathElementIndex = 0;
        currentSelectorPathIndex++;
      }

      final newElements = <Node>[
        // As the `slice` of JavaScript, this is empty when the end is before.
        ...selector.elements.take(match.index).skip(currentSelectorPathElementIndex),
        firstElement,
        ...replacementSelector.elements.skip(1),
      ];

      if (currentSelectorPathIndex == match.pathIndex && matchIndex > 0) {
        path.last.elements = [...path.last.elements, ...newElements];
      } else {
        path
          ..addAll(selectorPath.take(match.pathIndex).skip(currentSelectorPathIndex))
          ..add(Selector(newElements));
      }
      currentSelectorPathIndex = match.endPathIndex;
      currentSelectorPathElementIndex = match.endPathElementIndex;
      if (currentSelectorPathElementIndex >= selectorPath[currentSelectorPathIndex].elements.length) {
        currentSelectorPathElementIndex = 0;
        currentSelectorPathIndex++;
      }
    }

    if (currentSelectorPathIndex < selectorPath.length && currentSelectorPathElementIndex > 0) {
      addRest();
      currentSelectorPathIndex++;
    }

    path.addAll(selectorPath.skip(currentSelectorPathIndex));
    return [
      for (final selector in path)
        // we can re-use elements here, because the visibility property matters only for selectors
        selector.createDerived(selector.elements)..nodeVisible = isVisible,
    ];
  }
}
