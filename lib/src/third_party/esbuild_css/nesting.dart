// Ported from esbuild v0.28.2 `internal/css_parser/css_nesting.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// Porting note: compound selectors are values in Go. Here they are never
// changed in place: [NestingParser._substituteAmpersands] always adds new
// ones. `SSPseudoClassWithSelectorList` is a pointer there and is changed in
// place here too.

part of 'parser.dart';

typedef _Replacement = ComplexSelector Function(int loc);

final class _LowerNestingContext {
  _LowerNestingContext(this.parentSelectorsWithPseudo, this.parentSelectorsNoPseudo, this.loweredRules);

  _LowerNestingContext.child(_LowerNestingContext parent)
      : this(parent.parentSelectorsWithPseudo, parent.parentSelectorsNoPseudo, []);

  final List<ComplexSelector> parentSelectorsWithPseudo;
  final List<ComplexSelector> parentSelectorsNoPseudo;
  final List<Rule> loweredRules;

  /// Whether a style rule was added to [loweredRules], even if it was removed
  /// because it was empty. esbuild prints a block for such a list, and `;` for
  /// one that nothing was ever added to.
  bool hadStyleRules = false;
}

int _compoundSelectorTermCount(CompoundSelector sel) {
  var count = 0;
  for (final ss in sel.subclassSelectors) {
    count++;
    final list = ss.data;
    if (list is SSPseudoClassWithSelectorList) count += _complexSelectorTermCount(list.selectors);
  }
  return count;
}

int _complexSelectorTermCount(List<ComplexSelector> selectors) {
  var count = 0;
  for (final sel in selectors) {
    for (final inner in sel.selectors) {
      count += _compoundSelectorTermCount(inner);
    }
  }
  return count;
}

extension NestingParser on Parser {
  /// Adds [rule] to [results] without nested style rules.
  void lowerNestingInRule(Rule rule, List<Rule> results) {
    List<Rule> lowerAll(List<Rule> children) {
      final rules = <Rule>[];
      for (final child in children) {
        lowerNestingInRule(child, rules);
      }
      return rules;
    }

    switch (rule.data) {
      case final RSelector r:
        ComplexSelector scope(int loc) => ComplexSelector([
              CompoundSelector(subclassSelectors: [SubclassSelector(SSPseudoClass('scope', null, false), loc, loc)])
            ]);

        final parentSelectorsWithPseudo = <ComplexSelector>[];
        final parentSelectorsNoPseudo = <ComplexSelector>[];
        for (final sel in r.selectors) {
          // Top-level "&" should be replaced with ":scope" to avoid recursion.
          // From https://www.w3.org/TR/css-nesting-1/#nest-selector:
          //
          //   "When used in the selector of a nested style rule, the nesting
          //   selector represents the elements matched by the parent rule. When
          //   used in any other context, it represents the same elements as
          //   :scope in that context (unless otherwise defined)."
          final substituted = <CompoundSelector>[];
          for (final x in sel.selectors) {
            _substituteAmpersands(x, scope, substituted);
          }
          final lowered = ComplexSelector(substituted);

          // Filter out pseudo elements because they are ignored by nested
          // style rules: they are not valid within :is()
          // (https://www.w3.org/TR/selectors-4/#matches-pseudo).
          //
          // Note: This is only for the parent selector list that is used to
          // substitute "&" within child rules.
          if (!sel.usesPseudoElement()) parentSelectorsNoPseudo.add(lowered);

          // The filtering doesn't seem to apply when the nested rule is an
          // at-rule. See: https://github.com/evanw/esbuild/issues/4265
          parentSelectorsWithPseudo.add(lowered);
        }
        r.selectors = List.of(parentSelectorsWithPseudo);

        // Emit this selector before its nested children.
        final start = results.length;
        results.add(rule);

        // Lower all children and filter out ones that become empty.
        final context = _LowerNestingContext(parentSelectorsWithPseudo, parentSelectorsNoPseudo, results);
        r.rules = _lowerNestingInRulesAndReturnRemaining(r.rules, context);

        // Omit this selector entirely if it's now empty.
        if (r.rules.isEmpty) results.removeAt(start);
        return;

      case final RKnownAt r:
        final rules = r.rules ?? const [];
        r.rules = rules.isEmpty ? null : lowerAll(rules);

      case final RAtLayer r:
        final rules = r.rules ?? const [];
        r.rules = rules.isEmpty ? null : lowerAll(rules);

      case final RAtMedia r:
        r.rules = lowerAll(r.rules);

      default:
    }

    results.add(rule);
  }

  /// Lowers all children and filters out the ones that become empty.
  List<Rule> _lowerNestingInRulesAndReturnRemaining(List<Rule> rules, _LowerNestingContext context) {
    final remaining = <Rule>[];
    for (final child in rules) {
      final rule = _lowerNestingInRuleWithContext(child, context);
      if (rule != null) remaining.add(rule);
    }
    return remaining;
  }

  void _addExpansionError(int loc, int n) {
    log.error(
        loc,
        0,
        'CSS nesting is causing too much expansion (CSS nesting expansion was terminated because a rule was '
        'generated with $n selectors. This limit exists to prevent using too much time and/or memory. Please change '
        'your CSS to use fewer levels of nesting.)');
  }

  Rule? _lowerNestingInRuleWithContext(Rule rule, _LowerNestingContext context) {
    final parents = context.parentSelectorsNoPseudo;

    // The lowered children of an at-rule, with its own declarations in the
    // parent selector.
    final child = _LowerNestingContext.child(context);
    List<Rule> lowerAtRule(List<Rule> rules) {
      final remaining = _lowerNestingInRulesAndReturnRemaining(rules, child);
      return [
        if (remaining.isNotEmpty)
          Rule(rule.loc, RSelector(List.of(context.parentSelectorsWithPseudo), remaining, 0)),
        ...child.loweredRules,
      ];
    }

    switch (rule.data) {
      case final RSelector r:
        final oldSelectorsLength = r.selectors.length;
        final oldSelectorsComplexity = _complexSelectorTermCount(r.selectors);

        // "a { & b {} }" => "a b {}"
        // "a { &b {} }" => "a:is(b) {}"
        // "a { &:hover {} }" => "a:hover {}"
        // ".x { &b {} }" => "b.x {}"
        // "a, b { .c, d {} }" => ":is(a, b) :is(.c, d) {}"
        // "a, b { &.c, & d, e & {} }" => ":is(a, b).c, :is(a, b) d, e :is(a, b) {}"

        // Pass 1: Canonicalize and analyze our selectors. Inject the implicit
        // "&" now for simplicity later on.
        final canonical = [
          for (final sel in r.selectors)
            sel.isRelative()
                ? ComplexSelector([
                    CompoundSelector(nestingSelectorLocs: [rule.loc]),
                    ...sel.selectors
                  ])
                : sel,
        ];

        // Pass 2: Substitute "&" for the parent selector.
        if (!options.lowers(CssFeature.isPseudoClass) || parents.length <= 1) {
          // If we can use ":is", or we don't have to because there's only one
          // parent selector, or we are using ":is()" to match zero parent
          // selectors (even if ":is" is unsupported), then substituting "&"
          // for the parent selector is easy.
          r.selectors = [
            for (final complex in canonical) _substituteAll(complex, _multipleComplexSelectorsToSingle(parents)),
          ];
        } else {
          // Otherwise if we can't use ":is", every combination is generated:
          //
          //   .first, .second { & > & { color: red } }
          //
          // becomes:
          //
          //   .first > .first, .first > .second,
          //   .second > .first, .second > .second { color: red }
          final selectors = <ComplexSelector>[];
          final indices = <int>[];
          while (true) {
            // Every time we encounter another "&", add another dimension.
            var offset = 0;
            ComplexSelector parent(int loc) {
              if (offset == indices.length) indices.add(0);
              return parents[indices[offset++]];
            }

            // Do the substitution for this particular combination.
            for (final complex in canonical) {
              selectors.add(_substituteAll(complex, parent));
              offset = 0;
            }

            // Do addition with carry on the indices across dimensions.
            var carry = indices.length;
            while (carry > 0) {
              if (indices[carry - 1] + 1 < parents.length) {
                indices[carry - 1]++;
                break;
              }
              indices[carry - 1] = 0;
              carry--;
            }
            if (carry == 0) break;
          }
          r.selectors = selectors;
        }

        // Put limits on the combinatorial explosion to avoid using too much
        // time and/or memory.
        final n = r.selectors.length;
        if (n > oldSelectorsLength && n > 0xFF00) {
          _addExpansionError(rule.loc, n);
          return null;
        }
        final complexity = _complexSelectorTermCount(r.selectors);
        if (complexity > oldSelectorsComplexity && complexity > 0xFF00) {
          _addExpansionError(rule.loc, complexity);
          return null;
        }

        // Lower all child rules using our newly substituted selector.
        lowerNestingInRule(rule, context.loweredRules);
        context.hadStyleRules = true;
        return null;

      case final RKnownAt r:
        // "div { @supports (color: red) { color: red } }" "@supports (color: red) { div { color: red } }"
        // "div { @supports (color: red) { &:hover { color: red } } }" "@supports (color: red) { div:hover { color: red } }"
        final rules = lowerAtRule(r.rules ?? const []);
        if (rules.isNotEmpty) {
          r.rules = rules;
          context.loweredRules.add(rule);
        }
        return null;

      case final RAtMedia r:
        // "div { @media screen { color: red } }" "@media screen { div { color: red } }"
        // "div { @media screen { &:hover { color: red } } }" "@media screen { div:hover { color: red } }"
        final rules = lowerAtRule(r.rules);
        if (rules.isNotEmpty) {
          r.rules = rules;
          context.loweredRules.add(rule);
        }
        return null;

      case final RAtLayer r:
        // "div { @layer foo { color: red } }" "@layer foo { div { color: red } }"
        // "div { @layer foo { &:hover { color: red } } }" "@layer foo { div:hover { color: red } }"
        // "div { @layer foo {} }" => "@layer foo {}" (layers have side effects, so don't remove empty ones)
        final rules = lowerAtRule(r.rules ?? const []);
        r.rules = rules.isEmpty && !child.hadStyleRules ? null : rules;
        context.loweredRules.add(rule);
        return null;

      default:
        return rule;
    }
  }

  ComplexSelector _substituteAll(ComplexSelector complex, _Replacement replacement) {
    final results = <CompoundSelector>[];
    for (final compound in complex.selectors) {
      _substituteAmpersands(compound, replacement, results);
    }
    return ComplexSelector(results);
  }

  void _substituteAmpersands(CompoundSelector sel, _Replacement replacementOf, List<CompoundSelector> results,
      {bool stripLeadingCombinator = false}) {
    var typeSelector = sel.typeSelector;
    var subclassSelectors = sel.subclassSelectors;
    var combinator = sel.combinator;

    for (final loc in sel.nestingSelectorLocs) {
      final replacement = replacementOf(loc);

      // Convert the replacement to a single compound selector.
      final CompoundSelector single;
      if (combinator.byte == 0 && (replacement.selectors.length == 1 || results.isEmpty)) {
        // ".foo { :hover & {} }" => ":hover .foo {}"
        // ".foo .bar { &:hover {} }" => ".foo .bar:hover {}"
        final last = replacement.selectors.length - 1;
        results.addAll(replacement.selectors.getRange(0, last));
        single = replacement.selectors[last];
        combinator = stripLeadingCombinator ? Combinator.none : single.combinator;
      } else if (replacement.selectors.length == 1) {
        // ".foo { > &:hover {} }" => ".foo > .foo:hover {}"
        single = replacement.selectors[0];
      } else {
        // ".foo .bar { :hover & {} }" => ":hover :is(.foo .bar) {}"
        // ".foo .bar { > &:hover {} }" => ".foo .bar > :is(.foo .bar):hover {}"
        _reportNestingWithGeneratedPseudoClassIs(loc);
        single = CompoundSelector(subclassSelectors: [_isPseudoClass([replacement.clone()], loc, loc)]);
      }

      final prefix = <SubclassSelector>[];

      // Insert the type selector.
      if (single.typeSelector != null) {
        if (typeSelector != null) {
          _reportNestingWithGeneratedPseudoClassIs(loc);
          final (start, end) = typeSelector.range();
          prefix.add(_isPseudoClass([
            ComplexSelector([CompoundSelector(typeSelector: typeSelector)])
          ], start, end));
        }
        typeSelector = single.typeSelector;
      }

      // Insert the subclass selectors.
      prefix.addAll(single.subclassSelectors);

      // Write the changes back.
      if (prefix.isNotEmpty) subclassSelectors = [...prefix, ...subclassSelectors];
    }

    // "div { :is(&.foo) {} }" => ":is(div.foo) {}"
    for (final ss in subclassSelectors) {
      final data = ss.data;
      if (data is! SSPseudoClassWithSelectorList) continue;
      final outer = <ComplexSelector>[];
      for (final complex in data.selectors) {
        final inner = <CompoundSelector>[];
        for (final compound in complex.selectors) {
          _substituteAmpersands(compound, replacementOf, inner, stripLeadingCombinator: true);
        }
        outer.add(ComplexSelector(inner));
      }
      data.selectors = outer;
    }

    results.add(CompoundSelector(
        typeSelector: typeSelector,
        subclassSelectors: subclassSelectors,
        combinator: combinator,
        wasEmptyFromLocalOrGlobal: sel.wasEmptyFromLocalOrGlobal));
  }

  static SubclassSelector _isPseudoClass(List<ComplexSelector> selectors, int start, int end) =>
      SubclassSelector(SSPseudoClassWithSelectorList(PseudoClassKind.is_, selectors, NthIndex('', '')), start, end);

  /// Turns the list of selectors into a single selector by wrapping lists
  /// without a single element with ":is(...)". Note that this may result in an
  /// empty ":is()" selector (which matches nothing).
  _Replacement _multipleComplexSelectorsToSingle(List<ComplexSelector> selectors) {
    if (selectors.length == 1) return (_) => selectors[0];

    // "> a, > b" => "> :is(a, b)" (the caller should have already checked that
    // all leading combinators are the same)
    final leadingCombinator = selectors.isEmpty ? Combinator.none : selectors.last.selectors[0].combinator;
    final clones = [for (final sel in selectors) sel.clone()];
    return (loc) => ComplexSelector([
          CompoundSelector(combinator: leadingCombinator, subclassSelectors: [_isPseudoClass(clones, loc, loc)])
        ]);
  }

  void _reportNestingWithGeneratedPseudoClassIs(int loc) {
    // Only warn at each location once.
    if (!options.lowers(CssFeature.isPseudoClass) || !nestingWarnings.add(loc)) return;
    final targets = options.targets;
    log.warning(
        loc,
        1,
        'Transforming this CSS nesting syntax is not supported in the configured target environment'
        '${targets == null ? '' : ' ($targets)'}: it must generate an ":is(...)", a pseudo-class that some of these '
        'browsers do not support');
  }
}
