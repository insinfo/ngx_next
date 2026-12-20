// Ported from esbuild v0.28.2 `internal/css_parser/css_decls.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

/// Stands in for esbuild's zero `css_ast.Rule{}` (a removed rule, whose
/// `Loc` is 0): the box and border-radius trackers replace merged
/// declarations with it and [DeclsParser.processDeclarations] compacts them
/// away. Compared with [identical].
final Rule _removedRule = Rule(0, RComment(''));

/// Expands 1-4 tokens into the four box sides (top, right, bottom, left), or
/// null if a token is not numeric (or [allowedIdent]).
List<Token>? expandTokenQuad(List<Token> tokens, String allowedIdent) {
  final n = tokens.length;
  if (n < 1 || n > 4) return null;

  // Don't do this if we encounter any unexpected tokens such as "var()".
  for (var i = 0; i < n; i++) {
    final t = tokens[i];
    if (!T.isNumeric(t.kind) &&
        (t.kind != T.ident || allowedIdent == '' || t.text != allowedIdent)) {
      return null;
    }
  }

  final r0 = tokens[0];
  final r1 = n > 1 ? tokens[1] : r0;
  final r2 = n > 2 ? tokens[2] : r0;
  final r3 = n > 3 ? tokens[3] : r1;
  return [r0, r1, r2, r3];
}

List<Token> compactTokenQuad(
    Token a, Token b, Token c, Token d, bool minifyWhitespace) {
  var tokens = [a, b, c, d];
  if (tokens[3].equalIgnoringWhitespace(tokens[1])) {
    if (tokens[2].equalIgnoringWhitespace(tokens[0])) {
      if (tokens[1].equalIgnoringWhitespace(tokens[0])) {
        tokens = tokens.sublist(0, 1);
      } else {
        tokens = tokens.sublist(0, 2);
      }
    } else {
      tokens = tokens.sublist(0, 3);
    }
  }
  for (var i = 0; i < tokens.length; i++) {
    var whitespace = 0;
    if (!minifyWhitespace || i > 0) whitespace |= whitespaceBefore;
    if (i + 1 < tokens.length) whitespace |= whitespaceAfter;
    tokens[i] = tokens[i].withWhitespace(whitespace);
  }
  return tokens;
}

extension DeclsParser on Parser {
  Token commaToken(int loc) => Token(
        kind: T.comma,
        text: ',',
        loc: loc,
        whitespace: minifyWhitespace ? 0 : whitespaceAfter,
      );

  List<Rule> processDeclarations(List<Rule> rules) {
    final margin = BoxTracker(D.margin, 'margin', allowAuto: true);
    final padding = BoxTracker(D.padding, 'padding', allowAuto: false);
    // Don't automatically generate the "inset" property if it's not supported.
    final lowersInset = options.lowers(CssFeature.insetProperty);
    final inset = BoxTracker(lowersInset ? 0 : D.inset, lowersInset ? '' : 'inset', allowAuto: true);
    final borderRadius = BorderRadiusTracker();
    final rewrittenRules = <Rule>[];
    final wouldClipColorFlag = BoolRef();
    Set<String>? declarationKeys;

    // TODO(styles): CSS modules ("composes" property tracking) are not ported.

    for (var i = 0; i < rules.length; i++) {
      var rule = rules[i];
      rewrittenRules.add(rule);
      final data = rule.data;
      if (data is! RDeclaration) continue;
      var decl = data;

      // If the previous loop iteration would have clipped a color, we will
      // duplicate it and insert the clipped copy before the unclipped copy.
      BoolRef? wouldClipColor;
      if (wouldClipColorFlag.value) {
        wouldClipColorFlag.value = false;
        decl = RDeclaration(decl.key, decl.keyText, decl.keyStart, decl.keyEnd,
            cloneTokensWithoutImportRecords(decl.value), decl.important);
        rule = Rule(rule.loc, decl);
        final n = rewrittenRules.length - 2;
        final unclipped = rewrittenRules[n];
        rewrittenRules
          ..length = n
          ..add(rule)
          ..add(unclipped);
      } else {
        wouldClipColor = wouldClipColorFlag;
      }

      switch (decl.key) {
        case D.composes:
          // Only processed in "local-css"/"global-css" mode (CSS modules),
          // which is not ported; otherwise left untouched like esbuild does.
          break;

        case D.background:
          for (var j = 0; j < decl.value.length; j++) {
            var t = decl.value[j];
            t = lowerAndMinifyColor(t, wouldClipColor);
            t = lowerAndMinifyGradient(t, wouldClipColor);
            decl.value[j] = t;
          }

        case D.backgroundImage || D.borderImage || D.maskImage:
          for (var j = 0; j < decl.value.length; j++) {
            decl.value[j] =
                lowerAndMinifyGradient(decl.value[j], wouldClipColor);
          }

        case D.backgroundColor ||
              D.borderBlockEndColor ||
              D.borderBlockStartColor ||
              D.borderBottomColor ||
              D.borderColor ||
              D.borderInlineEndColor ||
              D.borderInlineStartColor ||
              D.borderLeftColor ||
              D.borderRightColor ||
              D.borderTopColor ||
              D.caretColor ||
              D.color ||
              D.columnRuleColor ||
              D.fill ||
              D.floodColor ||
              D.lightingColor ||
              D.outlineColor ||
              D.stopColor ||
              D.stroke ||
              D.textDecorationColor ||
              D.textEmphasisColor:
          if (decl.value.length == 1) {
            decl.value[0] = lowerAndMinifyColor(decl.value[0], wouldClipColor);
          }

        case D.transform:
          if (minifySyntax) decl.value = mangleTransforms(decl.value);

        case D.boxShadow:
          decl.value = lowerAndMangleBoxShadows(decl.value, wouldClipColor);

        // Container name
        case D.container:
          processContainerShorthand(decl.value);
        case D.containerName:
          processContainerName(decl.value);

        // Animation name
        case D.animation:
          processAnimationShorthand(decl.value);
        case D.animationName:
          processAnimationName(decl.value);

        // List style
        case D.listStyle:
          processListStyleShorthand(decl.value);
        case D.listStyleType:
          if (decl.value.length == 1) processListStyleType(decl.value, 0);

        // Font
        case D.font:
          if (minifySyntax) decl.value = mangleFont(decl.value);
        case D.fontFamily:
          if (minifySyntax) {
            final value = mangleFontFamily(decl.value);
            if (value != null) decl.value = value;
          }
        case D.fontWeight:
          if (decl.value.length == 1 && minifySyntax) {
            decl.value[0] = mangleFontWeight(decl.value[0]);
          }

        // Margin
        case D.margin:
          if (minifySyntax) {
            margin.mangleSides(rewrittenRules, decl, minifyWhitespace);
          }
        case D.marginTop:
          if (minifySyntax) {
            margin.mangleSide(rewrittenRules, decl, minifyWhitespace, boxTop);
          }
        case D.marginRight:
          if (minifySyntax) {
            margin.mangleSide(rewrittenRules, decl, minifyWhitespace, boxRight);
          }
        case D.marginBottom:
          if (minifySyntax) {
            margin.mangleSide(
                rewrittenRules, decl, minifyWhitespace, boxBottom);
          }
        case D.marginLeft:
          if (minifySyntax) {
            margin.mangleSide(rewrittenRules, decl, minifyWhitespace, boxLeft);
          }

        // Padding
        case D.padding:
          if (minifySyntax) {
            padding.mangleSides(rewrittenRules, decl, minifyWhitespace);
          }
        case D.paddingTop:
          if (minifySyntax) {
            padding.mangleSide(rewrittenRules, decl, minifyWhitespace, boxTop);
          }
        case D.paddingRight:
          if (minifySyntax) {
            padding.mangleSide(
                rewrittenRules, decl, minifyWhitespace, boxRight);
          }
        case D.paddingBottom:
          if (minifySyntax) {
            padding.mangleSide(
                rewrittenRules, decl, minifyWhitespace, boxBottom);
          }
        case D.paddingLeft:
          if (minifySyntax) {
            padding.mangleSide(rewrittenRules, decl, minifyWhitespace, boxLeft);
          }

        // Inset
        case D.inset:
          final lowered = lowersInset ? _lowerInset(rule.loc, decl) : null;
          if (lowered != null) {
            rewrittenRules.removeLast();
            for (var side = 0; side < 4; side++) {
              rewrittenRules.add(Rule(rule.loc, lowered[side]));
              if (minifySyntax) inset.mangleSide(rewrittenRules, lowered[side], minifyWhitespace, side);
            }
          } else if (minifySyntax) {
            inset.mangleSides(rewrittenRules, decl, minifyWhitespace);
          }
        case D.top:
          if (minifySyntax) {
            inset.mangleSide(rewrittenRules, decl, minifyWhitespace, boxTop);
          }
        case D.right:
          if (minifySyntax) {
            inset.mangleSide(rewrittenRules, decl, minifyWhitespace, boxRight);
          }
        case D.bottom:
          if (minifySyntax) {
            inset.mangleSide(rewrittenRules, decl, minifyWhitespace, boxBottom);
          }
        case D.left:
          if (minifySyntax) {
            inset.mangleSide(rewrittenRules, decl, minifyWhitespace, boxLeft);
          }

        // Border radius
        case D.borderRadius:
          if (minifySyntax) {
            borderRadius.mangleCorners(rewrittenRules, decl, minifyWhitespace);
          }
        case D.borderTopLeftRadius:
          if (minifySyntax) {
            borderRadius.mangleCorner(
                rewrittenRules, decl, minifyWhitespace, borderRadiusTopLeft);
          }
        case D.borderTopRightRadius:
          if (minifySyntax) {
            borderRadius.mangleCorner(
                rewrittenRules, decl, minifyWhitespace, borderRadiusTopRight);
          }
        case D.borderBottomRightRadius:
          if (minifySyntax) {
            borderRadius.mangleCorner(rewrittenRules, decl, minifyWhitespace,
                borderRadiusBottomRight);
          }
        case D.borderBottomLeftRadius:
          if (minifySyntax) {
            borderRadius.mangleCorner(
                rewrittenRules, decl, minifyWhitespace, borderRadiusBottomLeft);
          }
      }

      final prefixes = options.prefixes[decl.key] ?? 0;
      if (prefixes != 0) {
        final keys = declarationKeys ??= {
          for (final rule in rules)
            if (rule.data case final RDeclaration decl) decl.keyText,
        };
        for (final (prefix, text) in _prefixes) {
          if (prefixes & prefix != 0) _insertPrefixedDeclaration(rewrittenRules, text, rule.loc, decl, keys);
        }
      }

      // If this loop iteration would have clipped a color, the out-of-gamut
      // colors will not be clipped and this flag will be set. We then set up
      // the next iteration of the loop to duplicate this rule and process it
      // again with color clipping enabled.
      if (wouldClipColorFlag.value) {
        if (options.lowers(CssFeature.colorFunctions)) {
          // Only do this if there was no previous instance of that property so
          // we avoid overwriting any manually-specified fallback values.
          for (var j = rewrittenRules.length - 2; j >= 0; j--) {
            final prev = rewrittenRules[j].data;
            if (prev is RDeclaration && prev.key == decl.key) {
              wouldClipColorFlag.value = false;
              break;
            }
          }
          if (wouldClipColorFlag.value) {
            // Process this rule again so we can generate the clipped version
            // next time.
            i--;
            continue;
          }
        }
        wouldClipColorFlag.value = false;
      }
    }

    // Compact removed rules.
    if (minifySyntax) {
      var end = 0;
      for (final rule in rewrittenRules) {
        if (!identical(rule, _removedRule)) rewrittenRules[end++] = rule;
      }
      rewrittenRules.length = end;
    }

    return rewrittenRules;
  }

  static const List<(int, String)> _prefixes = [
    (CssPrefix.webkit, '-webkit-'),
    (CssPrefix.khtml, '-khtml-'),
    (CssPrefix.moz, '-moz-'),
    (CssPrefix.ms, '-ms-'),
    (CssPrefix.o, '-o-'),
  ];

  void _insertPrefixedDeclaration(
      List<Rule> rules, String prefix, int loc, RDeclaration decl, Set<String> declarationKeys) {
    var keyText = prefix + decl.keyText;

    // Don't insert a prefixed declaration if there already is one. The value
    // is ignored, which matches the behavior of "autoprefixer".
    if (declarationKeys.contains(keyText)) return;

    bool isIdent(List<Token> value, String text) =>
        value.length == 1 && value[0].kind == T.ident && equalFold(value[0].text, text);

    final value = cloneTokensWithoutImportRecords(decl.value);
    void replace(String text) => value[0] = value[0].copyWith(text: text);

    // Additional special cases for when the prefix applies, and for how to
    // transform the contents.
    switch (decl.key) {
      case D.backgroundClip:
        // The prefix is only needed for "background-clip: text".
        if (!isIdent(value, 'text')) return;

      case D.position:
        // The prefix is only needed for "position: sticky". It applies to the
        // value, not the property.
        if (!isIdent(value, 'sticky')) return;
        keyText = decl.keyText;
        replace('-webkit-sticky');

      case D.width || D.minWidth || D.maxWidth || D.height || D.minHeight || D.maxHeight:
        // The prefix is only needed for "width: stretch". It applies to the
        // value, not the property.
        if (!isIdent(value, 'stretch')) return;
        keyText = decl.keyText;
        if (prefix == '-webkit-') replace('-webkit-fill-available');
        if (prefix == '-moz-') replace('-moz-available');

      case D.userSelect:
        // The prefix applies to the value as well as the property.
        if (prefix == '-moz-' && isIdent(value, 'none')) replace('-moz-none');

      case D.maskComposite:
        // WebKit uses different names for these values.
        if (prefix == '-webkit-') {
          for (var i = 0; i < value.length; i++) {
            if (value[i].kind != T.ident) continue;
            final text = switch (value[i].text) {
              'add' => 'source-over',
              'subtract' => 'source-out',
              'intersect' => 'source-in',
              'exclude' => 'xor',
              final text => text,
            };
            value[i] = value[i].copyWith(text: text);
          }
        }
    }

    // If we didn't change the key, manually search for a previous duplicate
    // rule.
    if (keyText == decl.keyText) {
      for (final rule in rules) {
        final prev = rule.data;
        if (prev is RDeclaration && prev.keyText == keyText && tokensEqual(prev.value, value)) return;
      }
    }

    // Insert the prefixed declaration before the latest one.
    rules
      ..last = Rule(loc, RDeclaration(0, keyText, decl.keyStart, decl.keyEnd, value, decl.important))
      ..add(Rule(loc, decl));
  }

  /// The `top`, `right`, `bottom` and `left` declarations of an `inset` one.
  List<RDeclaration>? _lowerInset(int loc, RDeclaration decl) {
    final tokens = expandTokenQuad(decl.value, '');
    if (tokens == null) return null;
    final mask = minifyWhitespace ? 0 : ~whitespaceAfter;
    RDeclaration side(int key, String keyText, int i) => RDeclaration(key, keyText, decl.keyStart, decl.keyEnd,
        [tokens[i].withWhitespace(tokens[i].whitespace & mask)], decl.important);
    return [
      side(D.top, 'top', boxTop),
      side(D.right, 'right', boxRight),
      side(D.bottom, 'bottom', boxBottom),
      side(D.left, 'left', boxLeft),
    ];
  }
}
