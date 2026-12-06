// Ported from esbuild v0.28.2 `internal/css_parser/css_parser_selector.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// CSS modules are off (esbuild's `symbolModeDisabled`), so `:local` and
// `:global` are ordinary pseudo-classes and the CSS-modules-only flattening
// (`flattenLocalAndGlobalSelectors`, `mergeCompoundSelectors`,
// `containsLocalOrGlobalSelector`) reduces to appending the selector.

part of 'parser.dart';

// Leading ampersand analysis results.
const int _cannotRemoveLeadingAmpersand = 0;
const int _canAlwaysRemoveLeadingAmpersand = 1;
const int _canRemoveLeadingAmpersandIfNotFirst = 2;

int analyzeLeadingAmpersand(ComplexSelector sel, bool isDeclarationContext) {
  if (sel.selectors.length > 1) {
    final first = sel.selectors[0];
    if (first.isSingleAmpersand()) {
      final second = sel.selectors[1];
      final rest = ComplexSelector(sel.selectors.sublist(1));
      if (second.combinator.byte == 0 && rest.containsNestingCombinator()) {
        // ".foo { & &.bar {} }" => ".foo { & &.bar {} }"
        // ".foo { & .bar:not(& .baz) {} }" => ".foo { & .bar:not(& .baz) {} }"
        // A selector that does not start with a combinator but contains "&"
        // is non-relative, so the leading "&" must stay.
      } else if (second.combinator.byte != 0 ||
          second.typeSelector == null ||
          !isDeclarationContext) {
        // "& + div {}" => "+ div {}"
        // "& div {}" => "div {}"
        // ".foo { & + div {} }" => ".foo { + div {} }"
        // ".foo { & + &.bar {} }" => ".foo { + &.bar {} }"
        // ".foo { & :hover {} }" => ".foo { :hover {} }"
        return _canAlwaysRemoveLeadingAmpersand;
      } else {
        // ".foo { & div {} }"
        // ".foo { .bar, & div {} }" => ".foo { .bar, div {} }"
        //
        // A leading "&" is kept before identifiers so the output still works
        // in browsers that predate the relaxed nesting syntax
        // (https://github.com/w3c/csswg-drafts/issues/7961).
        return _canRemoveLeadingAmpersandIfNotFirst;
      }
    }
  } else {
    // "& {}" => "& {}"
  }
  return _cannotRemoveLeadingAmpersand;
}

/// esbuild `parseInteger`: the integer without leading zeros, or null.
String? parseInteger(String text) {
  final n = text.length;
  if (n == 0) return null;

  // Trim leading zeros.
  var start = 0;
  while (start < n && text.codeUnitAt(start) == 0x30) {
    start++;
  }

  // Make sure remaining characters are digits.
  if (start == n) return '0';
  for (var i = start; i < n; i++) {
    final c = text.codeUnitAt(i);
    if (c < 0x30 || c > 0x39) return null;
  }
  return text.substring(start);
}

extension SelectorParser on Parser {
  /// esbuild `parseSelectorList`: null when not ok.
  List<ComplexSelector>? parseSelectorList(ParseSelectorOpts opts) {
    // Potentially parse an empty list for ":is()" and ":where()".
    if (opts.isForgivingSelectorList &&
        opts.stopOnCloseParen &&
        peek(T.closeParen)) {
      return <ComplexSelector>[];
    }

    // Parse the first selector.
    final first = _parseComplexSelector(opts, isFirst: true);
    if (first == null) return null;
    // CSS modules are off: esbuild's `flattenLocalAndGlobalSelectors` only
    // appends the selector in that mode.
    final list = <ComplexSelector>[first];

    // Parse the remaining selectors.
    if (opts.onlyOneComplexSelector) {
      final t = current();
      if (t.kind == T.comma) {
        prevError = t.start;
        final kind = ':${PseudoClassKind.string(opts.pseudoClassKind)}(...)';
        log.warning(
            t.start,
            t.length,
            'Unexpected "," inside "$kind" (different CSS tools behave '
            "differently in this case, so esbuild doesn't allow it; either "
            'remove this comma or split this selector up into multiple '
            'comma-separated "$kind" selectors instead)');
        return null;
      }
    } else {
      skip:
      while (true) {
        eat(T.whitespace);
        if (!eat(T.comma)) break;
        eat(T.whitespace);
        final sel = _parseComplexSelector(opts);
        if (sel == null) return null;

        // Omit duplicate selectors.
        if (minifySyntax) {
          for (final existing in list) {
            if (sel.equal(existing)) continue skip;
          }
        }

        list.add(sel);
      }
    }

    // Remove the leading ampersand when minifying and it can be implied:
    //
    //   "a { & b {} }" => "a { b {} }"
    //
    // It can't be implied if it's not at the beginning, if there are
    // multiple of them, or if the list is inside of a pseudo-class selector:
    //
    //   "a { b & {} }"
    //   "a { & b & {} }"
    //   "a { :has(& b) {} }"
    if (minifySyntax && !opts.stopOnCloseParen) {
      for (var i = 1; i < list.length; i++) {
        if (analyzeLeadingAmpersand(list[i], opts.isDeclarationContext) !=
            _cannotRemoveLeadingAmpersand) {
          list[i].selectors = list[i].selectors.sublist(1);
        }
      }

      switch (analyzeLeadingAmpersand(list[0], opts.isDeclarationContext)) {
        case _canAlwaysRemoveLeadingAmpersand:
          list[0].selectors = list[0].selectors.sublist(1);

        case _canRemoveLeadingAmpersandIfNotFirst:
          for (var i = 1; i < list.length; i++) {
            final sel = list[i].selectors[0];
            if (sel.nestingSelectorLocs.isEmpty &&
                (sel.combinator.byte != 0 || sel.typeSelector == null)) {
              list[0].selectors = list[0].selectors.sublist(1);
              final tmp = list[0];
              list[0] = list[i];
              list[i] = tmp;
              break;
            }
          }
      }
    }

    return list;
  }

  ComplexSelector? _parseComplexSelector(ParseSelectorOpts opts,
      {bool isFirst = false}) {
    // This is an extension: https://drafts.csswg.org/css-nesting-1/
    var combinator = Combinator.none;
    if (!opts.noLeadingCombinator) {
      combinator = _parseCombinator();
      if (combinator.byte != 0) {
        nestingIsPresent = true;
        eat(T.whitespace);
      }
    }

    // Parent.
    final sel = _parseCompoundSelector(opts, isFirst: isFirst);
    if (sel == null) return null;
    sel.combinator = combinator;
    final result = ComplexSelector([sel]);

    final stop = opts.stopOnCloseParen ? T.closeParen : T.openBrace;
    while (true) {
      eat(T.whitespace);
      if (peek(T.endOfFile) || peek(T.comma) || peek(stop)) break;

      // Optional combinator.
      final combinator = _parseCombinator();
      if (combinator.byte != 0) eat(T.whitespace);

      // Child.
      final sel = _parseCompoundSelector(opts);
      if (sel == null) return null;
      sel.combinator = combinator;
      result.selectors.add(sel);
    }

    return result;
  }

  NameToken _nameToken() {
    final t = current();
    return NameToken(decoded(), t.start, t.end, t.kind);
  }

  CompoundSelector? _parseCompoundSelector(ParseSelectorOpts opts,
      {bool isFirst = false}) {
    final sel = CompoundSelector();
    final startLoc = current().start;

    // This is an extension: https://drafts.csswg.org/css-nesting-1/
    final hasLeadingNestingSelector = peek(T.delimAmpersand);
    if (hasLeadingNestingSelector) {
      nestingIsPresent = true;
      sel.nestingSelectorLocs.add(startLoc);
      advance();
    }

    // Parse the type selector.
    final typeSelectorLoc = current().start;
    switch (current().kind) {
      case T.delimBar || T.ident || T.delimAsterisk:
        NameToken name;
        NameToken? namespacePrefix;
        if (!peek(T.delimBar)) {
          name = _nameToken();
          advance();
        } else {
          // Hack: Create an empty "identifier" to represent this.
          name = const NameToken('', 0, 0, T.ident);
        }
        if (eat(T.delimBar)) {
          if (!peek(T.ident) && !peek(T.delimAsterisk)) {
            expect(T.ident);
            return null;
          }
          namespacePrefix = name;
          name = _nameToken();
          advance();
        }
        sel.typeSelector = NamespacedName(namespacePrefix, name);
    }

    // Parse the subclass selectors.
    subclassSelectors:
    while (true) {
      final subclassToken = current();

      switch (subclassToken.kind) {
        case T.hash:
          if ((subclassToken.flags & isID) == 0) break subclassSelectors;
          final nameLoc = subclassToken.start + 1;
          final name = decoded();
          sel.subclassSelectors.add(SubclassSelector(
              SSHash(symbolForName(nameLoc, name)),
              subclassToken.start,
              subclassToken.end));
          advance();

        case T.delimDot:
          advance();
          final nameToken = current();
          final name = decoded();
          sel.subclassSelectors.add(SubclassSelector(
              SSClass(symbolForName(nameToken.start, name)),
              subclassToken.start,
              nameToken.end));
          if (!expect(T.ident)) return null;

        case T.openBracket:
          final attr = _parseAttributeSelector();
          if (attr == null) return null;
          sel.subclassSelectors.add(attr);

        case T.colon:
          if (next().kind == T.colon) {
            // Special-case the start of the pseudo-element selector section.
            while (peek(T.colon)) {
              final firstColonLoc = current().start;
              final isElement = next().kind == T.colon;
              if (isElement) advance();
              final (pseudo, end) =
                  _parsePseudoClassSelector(firstColonLoc, isElement);

              // https://www.w3.org/TR/selectors-4/#single-colon-pseudos
              // The four Level 2 pseudo-elements may, for legacy reasons, be
              // represented with only a single ":" character at their start.
              if (minifySyntax && isElement) {
                if (pseudo is SSPseudoClass && (pseudo.args?.isEmpty ?? true)) {
                  switch (pseudo.name) {
                    case 'before' || 'after' || 'first-line' || 'first-letter':
                      pseudo.isElement = false;
                  }
                }
              }

              sel.subclassSelectors
                  .add(SubclassSelector(pseudo, firstColonLoc, end));
            }
            break subclassSelectors;
          }

          final (pseudo, end) =
              _parsePseudoClassSelector(subclassToken.start, false);
          sel.subclassSelectors
              .add(SubclassSelector(pseudo, subclassToken.start, end));

        case T.delimAmpersand:
          // This is an extension: https://drafts.csswg.org/css-nesting-1/
          nestingIsPresent = true;
          sel.nestingSelectorLocs.add(subclassToken.start);
          advance();

        default:
          break subclassSelectors;
      }
    }

    // The compound selector must be non-empty.
    if (sel.isInvalidBecauseEmpty()) {
      unexpected();
      return null;
    }

    // Note: "&div {}" was originally valid, but is now an invalid selector:
    // https://github.com/w3c/csswg-drafts/issues/8662#issuecomment-1514977935.
    // SASS uses that syntax to mean something very different.
    final typeSelector = sel.typeSelector;
    if (hasLeadingNestingSelector && typeSelector != null) {
      var rStart = typeSelectorLoc;
      final rEnd = at(index - 1).end;
      var text = typeSelector.name.text;
      final prefix = typeSelector.namespacePrefix;
      if (prefix != null) text = '${prefix.text}|$text';
      var suggestion = contents.substring(rStart, rEnd);
      String howToFix;
      if (isFirst) {
        suggestion = ':is($suggestion)';
        howToFix = 'You can wrap this selector in ":is(...)" as a workaround. ';
      } else {
        rStart = startLoc;
        suggestion += '&';
        howToFix =
            'You can move the "&" to the end of this selector as a workaround. ';
      }
      log.warning(
          rStart,
          rEnd - rStart,
          'Cannot use type selector "$text" directly after nesting selector '
          '"&" (CSS nesting syntax does not allow the "&" selector to come '
          'before a type selector. $howToFix'
          'This restriction exists to avoid problems with SASS nesting, where '
          'the same syntax means something very different that has no '
          'equivalent in real CSS (appending a suffix to the parent '
          'selector). Suggestion: "$suggestion")');
      return null;
    }

    // The type selector must always come first.
    switch (current().kind) {
      case T.delimBar || T.ident || T.delimAsterisk:
        unexpected();
        return null;
    }

    return sel;
  }

  /// esbuild `parseAttributeSelector`: null when the range is empty.
  SubclassSelector? _parseAttributeSelector() {
    final matchingLoc = current().start;
    advance();

    NameToken? namespacePrefix;
    NameToken name;

    // Parse the namespaced name.
    switch (current().kind) {
      case T.delimBar || T.delimAsterisk:
        // "[|x]"
        // "[*|x]"
        if (peek(T.delimAsterisk)) {
          namespacePrefix = _nameToken();
          advance();
        } else {
          // "[|attr]" is equivalent to "[attr]": default namespaces do not
          // apply to attributes.
        }
        if (!expect(T.delimBar)) return null;
        name = _nameToken();
        if (!expect(T.ident)) return null;

      default:
        // "[x]"
        // "[x|y]"
        name = _nameToken();
        if (!expect(T.ident)) return null;
        if (next().kind != T.delimEquals && eat(T.delimBar)) {
          namespacePrefix = name;
          name = _nameToken();
          if (!expect(T.ident)) return null;
        }
    }

    final attr = SSAttribute(NamespacedName(namespacePrefix, name), '', '', 0);

    // Parse the optional matcher operator.
    eat(T.whitespace);
    if (eat(T.delimEquals)) {
      attr.matcherOp = '=';
    } else {
      switch (current().kind) {
        case T.delimTilde:
          attr.matcherOp = '~=';
        case T.delimBar:
          attr.matcherOp = '|=';
        case T.delimCaret:
          attr.matcherOp = '^=';
        case T.delimDollar:
          attr.matcherOp = r'$=';
        case T.delimAsterisk:
          attr.matcherOp = '*=';
      }
      if (attr.matcherOp != '') {
        advance();
        if (!expect(T.delimEquals)) return null;
      }
    }

    // Parse the optional matcher value.
    if (attr.matcherOp != '') {
      eat(T.whitespace);
      if (!peek(T.string) && !peek(T.ident)) unexpected();
      attr.matcherValue = decoded();
      advance();
      eat(T.whitespace);
      if (peek(T.ident)) {
        final modifier = decoded();
        if (modifier.length == 1) {
          final c = modifier.codeUnitAt(0);
          if (c == 0x69 || c == 0x49 || c == 0x73 || c == 0x53) {
            attr.matcherModifier = c;
            advance();
          }
        }
      }
    }

    final close = current();
    var closeEnd = close.end;
    if (!expectWithMatchingLoc(T.closeBracket, matchingLoc)) {
      closeEnd = close.start;
    }
    if (closeEnd == matchingLoc) return null;
    return SubclassSelector(attr, matchingLoc, closeEnd);
  }

  /// esbuild `parsePseudoClassSelector`: the selector and its range end.
  (SS, int) _parsePseudoClassSelector(int loc, bool isElement) {
    advance();

    if (peek(T.function)) {
      final text = decoded();
      final matchingLoc = current().end - 1;
      advance();

      // Potentially parse a pseudo-class with a selector list.
      if (!isElement) {
        // CSS modules are off, so ":local()" and ":global()" don't change
        // whether names are local.
        int? kind;
        switch (text) {
          case 'global':
            kind = PseudoClassKind.global;
          case 'has':
            kind = PseudoClassKind.has;
          case 'is':
            kind = PseudoClassKind.is_;
          case 'local':
            kind = PseudoClassKind.local;
          case 'not':
            kind = PseudoClassKind.not;
          case 'nth-child':
            kind = PseudoClassKind.nthChild;
          case 'nth-last-child':
            kind = PseudoClassKind.nthLastChild;
          case 'nth-of-type':
            kind = PseudoClassKind.nthOfType;
          case 'nth-last-of-type':
            kind = PseudoClassKind.nthLastOfType;
          case 'where':
            kind = PseudoClassKind.where;
        }
        if (kind != null) {
          final old = index;
          if (PseudoClassKind.hasNthIndex(kind)) {
            eat(T.whitespace);

            // Parse the "An+B" syntax.
            final nthIndex = _parseNthIndex();
            if (nthIndex != null) {
              List<ComplexSelector>? selectors = <ComplexSelector>[];

              // Parse the optional "of" clause.
              if ((kind == PseudoClassKind.nthChild ||
                      kind == PseudoClassKind.nthLastChild) &&
                  peek(T.ident) &&
                  equalFold(decoded(), 'of')) {
                advance();
                eat(T.whitespace);
                selectors = parseSelectorList(const ParseSelectorOpts(
                    stopOnCloseParen: true, noLeadingCombinator: true));
              }

              // "2n+0" => "2n"
              if (minifySyntax) nthIndex.minify();

              // Match the closing ")".
              if (selectors != null) {
                final close = current();
                var closeEnd = close.end;
                if (!expectWithMatchingLoc(T.closeParen, matchingLoc)) {
                  closeEnd = close.start;
                }
                return (
                  SSPseudoClassWithSelectorList(kind, selectors, nthIndex),
                  closeEnd
                );
              }
            }
          } else {
            eat(T.whitespace);

            final selectors = parseSelectorList(ParseSelectorOpts(
              pseudoClassKind: kind,
              stopOnCloseParen: true,
              onlyOneComplexSelector: kind == PseudoClassKind.global ||
                  kind == PseudoClassKind.local,
              isForgivingSelectorList:
                  kind == PseudoClassKind.is_ || kind == PseudoClassKind.where,
            ));

            // Match the closing ")".
            if (selectors != null) {
              final close = current();
              var closeEnd = close.end;
              if (!expectWithMatchingLoc(T.closeParen, matchingLoc)) {
                closeEnd = close.start;
              }
              return (
                SSPseudoClassWithSelectorList(
                    kind, selectors, NthIndex('', '')),
                closeEnd
              );
            }
          }
          index = old;
        }
      }

      final (start, end) = _parseAnyValue();
      final args = convertTokens(start, end);
      final close = current();
      var closeEnd = close.end;
      if (!expectWithMatchingLoc(T.closeParen, matchingLoc)) {
        closeEnd = close.start;
      }
      return (SSPseudoClass(text, args, isElement), closeEnd);
    }

    final nameToken = current();
    final name = decoded();
    final sel = SSPseudoClass('', null, isElement);
    var nameEnd = nameToken.end;
    if (expect(T.ident)) {
      sel.name = name;
      // CSS modules are off: bare ":local"/":global" don't switch modes.
    } else {
      nameEnd = nameToken.start;
    }
    return (sel, nameEnd);
  }

  /// esbuild `parseAnyValue`: the `[start, end)` lexer token range.
  (int, int) _parseAnyValue() {
    // Reference: https://drafts.csswg.org/css-syntax-3/#typedef-declaration-value
    final stack = <int>[];
    final start = index;

    loop:
    while (true) {
      switch (current().kind) {
        case T.closeParen || T.closeBracket || T.closeBrace:
          if (stack.isEmpty || !peek(stack.last)) break loop;
          stack.removeLast();

        case T.semicolon || T.delimExclamation:
          if (stack.isEmpty) break loop;

        case T.openParen || T.function:
          stack.add(T.closeParen);

        case T.openBracket:
          stack.add(T.closeBracket);

        case T.openBrace:
          stack.add(T.closeBrace);

        case T.endOfFile:
          break loop;
      }

      advance();
    }

    if (index == start) unexpected();
    return (start, index);
  }

  Combinator _parseCombinator() {
    final t = current();
    switch (t.kind) {
      case T.delimGreaterThan:
        advance();
        return Combinator(t.start, 0x3E); // '>'
      case T.delimPlus:
        advance();
        return Combinator(t.start, 0x2B); // '+'
      case T.delimTilde:
        advance();
        return Combinator(t.start, 0x7E); // '~'
      default:
        return Combinator.none;
    }
  }

  /// esbuild `parseNthIndex`: null when not ok.
  NthIndex? _parseNthIndex() {
    const none = 0;
    const negative = 1;
    const positive = 2;

    // Reference: https://drafts.csswg.org/css-syntax-3/#anb-microsyntax
    var t0 = current();
    var text0 = decoded();

    // Handle "even" and "odd".
    if (t0.kind == T.ident && (text0 == 'even' || text0 == 'odd')) {
      advance();
      eat(T.whitespace);
      return NthIndex('', text0);
    }

    // Handle a single number.
    if (t0.kind == T.number) {
      var bNeg = false;
      if (text0.startsWith('-')) {
        bNeg = true;
        text0 = text0.substring(1);
      } else if (text0.startsWith('+')) {
        text0 = text0.substring(1);
      }
      var b = parseInteger(text0);
      if (b != null) {
        if (bNeg) b = '-$b';
        advance();
        eat(T.whitespace);
        return NthIndex('', b);
      }
      unexpected();
      return null;
    }

    var aSign = none;
    if (eat(T.delimPlus)) {
      aSign = positive;
      t0 = current();
      text0 = decoded();
    }

    // Everything from here must be able to contain an "n".
    if (t0.kind != T.ident && t0.kind != T.dimension) {
      unexpected();
      return null;
    }

    // Check for a leading sign.
    if (aSign == none) {
      if (text0.startsWith('-')) {
        aSign = negative;
        text0 = text0.substring(1);
      } else if (text0.startsWith('+')) {
        text0 = text0.substring(1);
      }
    }

    // The string must contain an "n".
    final n = text0.indexOf('n');
    if (n < 0) {
      unexpected();
      return null;
    }

    // Parse the number before the "n".
    String a;
    if (n == 0) {
      a = aSign == negative ? '-1' : '1';
    } else {
      var aInt = parseInteger(text0.substring(0, n));
      if (aInt == null) {
        unexpected();
        return null;
      }
      if (aSign == negative) aInt = '-$aInt';
      a = aInt;
    }
    text0 = text0.substring(n + 1);

    // Parse the stuff after the "n".
    var bSign = none;
    if (text0.startsWith('-')) {
      text0 = text0.substring(1);
      final b = parseInteger(text0);
      if (b != null) {
        advance();
        eat(T.whitespace);
        return NthIndex(a, '-$b');
      }
      bSign = negative;
    }
    if (text0 != '') {
      unexpected();
      return null;
    }
    advance();
    eat(T.whitespace);

    // Parse an optional sign delimiter.
    if (bSign == none) {
      if (eat(T.delimMinus)) {
        bSign = negative;
        eat(T.whitespace);
      } else if (eat(T.delimPlus)) {
        bSign = positive;
        eat(T.whitespace);
      }
    }

    // Parse an optional trailing number.
    final t1 = current();
    var text1 = decoded();
    if (t1.kind == T.number) {
      if (bSign == none) {
        if (text1.startsWith('-')) {
          bSign = negative;
          text1 = text1.substring(1);
        } else if (text1.startsWith('+')) {
          text1 = text1.substring(1);
        }
      }
      var b = parseInteger(text1);
      if (b != null) {
        if (bSign == negative) b = '-$b';
        advance();
        eat(T.whitespace);
        return NthIndex(a, b);
      }
    }

    // If there is a trailing sign, then there must also be a trailing number.
    if (bSign != none) {
      expect(T.number);
      return null;
    }

    return NthIndex(a, '');
  }
}
