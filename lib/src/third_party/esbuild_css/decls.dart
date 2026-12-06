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
    final inset = BoxTracker(D.inset, 'inset', allowAuto: true);
    final borderRadius = BorderRadiusTracker();
    final rewrittenRules = <Rule>[];
    final wouldClipColorFlag = BoolRef();

    // TODO(styles): lowering for targets without the "inset" property is not
    // ported (esbuild then disables the "inset" shorthand tracker).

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
          // TODO(styles): lowering for targets without the "inset" property
          // is not ported (esbuild `lowerInset`).
          if (minifySyntax) {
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

      // TODO(styles): vendor prefixing (esbuild `cssPrefixData` and
      // `insertPrefixedDeclaration`) is not ported.

      // If this loop iteration would have clipped a color, esbuild processes
      // the rule again with clipping enabled, but only for targets without
      // color functions.
      if (wouldClipColorFlag.value) {
        // TODO(styles): lowering for targets without color functions (the
        // clipped fallback declaration) is not ported.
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
}
