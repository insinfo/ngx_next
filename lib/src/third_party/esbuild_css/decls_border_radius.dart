// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_border_radius.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

const int borderRadiusTopLeft = 0;
const int borderRadiusTopRight = 1;
const int borderRadiusBottomRight = 2;
const int borderRadiusBottomLeft = 3;

final class BorderRadiusCorner {
  BorderRadiusCorner(
      this.firstToken, this.secondToken, this.unitSafety, this.ruleIndex,
      {this.wasSingleRule = false});

  /// esbuild's zero value: no token yet.
  BorderRadiusCorner.empty()
      : firstToken = _missingToken,
        secondToken = _missingToken,
        unitSafety = UnitSafetyTracker(),
        ruleIndex = 0,
        wasSingleRule = false;

  final Token firstToken;
  Token secondToken;
  final UnitSafetyTracker unitSafety;

  /// The index of the originating rule in the rules array.
  final int ruleIndex;

  /// True if the originating rule was just for this side.
  final bool wasSingleRule;
}

final class BorderRadiusTracker {
  List<BorderRadiusCorner> corners = _emptyCorners();

  /// True if all active rules were flagged as "!important".
  bool important = false;

  static List<BorderRadiusCorner> _emptyCorners() => [
        BorderRadiusCorner.empty(),
        BorderRadiusCorner.empty(),
        BorderRadiusCorner.empty(),
        BorderRadiusCorner.empty(),
      ];

  void updateCorner(
      List<Rule> rules, int corner, BorderRadiusCorner newCorner) {
    final old = corners[corner];
    if (old.firstToken.kind != T.endOfFile &&
        (!newCorner.wasSingleRule || old.wasSingleRule) &&
        old.unitSafety.status == unitSafe &&
        newCorner.unitSafety.status == unitSafe) {
      rules[old.ruleIndex] = _removedRule;
    }
    corners[corner] = newCorner;
  }

  void mangleCorners(
      List<Rule> rules, RDeclaration decl, bool minifyWhitespace) {
    // Reset if we see a change in the "!important" flag.
    if (important != decl.important) {
      corners = _emptyCorners();
      important = decl.important;
    }

    final tokens = decl.value;
    var beforeSplit = tokens.length;
    var afterSplit = tokens.length;

    // Search for the single slash if present.
    for (var i = 0; i < tokens.length; i++) {
      if (tokens[i].kind == T.delimSlash) {
        if (beforeSplit == tokens.length) {
          beforeSplit = i;
          afterSplit = i + 1;
        } else {
          // Multiple slashes are an error.
          corners = _emptyCorners();
          return;
        }
      }
    }

    // Use a single tracker for the whole rule.
    final unitSafety = UnitSafetyTracker();
    for (final t in tokens.sublist(0, beforeSplit)) {
      unitSafety.includeUnitOf(t);
    }
    for (final t in tokens.sublist(afterSplit)) {
      unitSafety.includeUnitOf(t);
    }

    final firstRadii = expandTokenQuad(tokens.sublist(0, beforeSplit), '');
    final lastRadii = expandTokenQuad(tokens.sublist(afterSplit), '');

    // Stop now if the pattern wasn't matched.
    if (firstRadii == null || (beforeSplit < afterSplit && lastRadii == null)) {
      corners = _emptyCorners();
      return;
    }

    // Handle the first radii.
    for (var corner = 0; corner < 4; corner++) {
      var t = firstRadii[corner];
      if (unitSafety.status == unitSafe) {
        t = t.turnLengthIntoNumberIfZero() ?? t;
      }
      updateCorner(rules, corner,
          BorderRadiusCorner(t, t, unitSafety, rules.length - 1));
    }

    // Handle the last radii.
    if (lastRadii != null) {
      for (var corner = 0; corner < 4; corner++) {
        var t = lastRadii[corner];
        if (unitSafety.status == unitSafe) {
          t = t.turnLengthIntoNumberIfZero() ?? t;
        }
        corners[corner].secondToken = t;
      }
    }

    // Success.
    compactRules(rules, decl.keyStart, decl.keyEnd, minifyWhitespace);
  }

  void mangleCorner(
      List<Rule> rules, RDeclaration decl, bool minifyWhitespace, int corner) {
    // Reset if we see a change in the "!important" flag.
    if (important != decl.important) {
      corners = _emptyCorners();
      important = decl.important;
    }

    final tokens = decl.value;
    if ((tokens.length == 1 && T.isNumeric(tokens[0].kind)) ||
        (tokens.length == 2 &&
            T.isNumeric(tokens[0].kind) &&
            T.isNumeric(tokens[1].kind))) {
      var firstToken = tokens[0];
      var secondToken = firstToken;
      if (tokens.length == 2) secondToken = tokens[1];

      // Check to see if these units are safe to use in every browser.
      final unitSafety = UnitSafetyTracker()
        ..includeUnitOf(firstToken)
        ..includeUnitOf(secondToken);

      // Only collapse "0unit" into "0" if the unit is safe.
      if (unitSafety.status == unitSafe) {
        final zero = firstToken.turnLengthIntoNumberIfZero();
        if (zero != null) {
          firstToken = zero;
          tokens[0] = firstToken;
        }
      }
      if (tokens.length == 2) {
        if (unitSafety.status == unitSafe) {
          final zero = secondToken.turnLengthIntoNumberIfZero();
          if (zero != null) {
            secondToken = zero;
            tokens[1] = secondToken;
          }
        }

        // If both tokens are equal, merge them into one.
        if (firstToken.equalIgnoringWhitespace(secondToken)) {
          tokens[0] =
              tokens[0].withWhitespace(tokens[0].whitespace & ~whitespaceAfter);
          decl.value = tokens.sublist(0, 1);
        }
      }

      updateCorner(
          rules,
          corner,
          BorderRadiusCorner(
              firstToken, secondToken, unitSafety, rules.length - 1,
              wasSingleRule: true));
      compactRules(rules, decl.keyStart, decl.keyEnd, minifyWhitespace);
    } else {
      corners = _emptyCorners();
    }
  }

  void compactRules(
      List<Rule> rules, int keyStart, int keyEnd, bool minifyWhitespace) {
    // All tokens must be present.
    if (corners[0].firstToken.kind == T.endOfFile ||
        corners[1].firstToken.kind == T.endOfFile ||
        corners[2].firstToken.kind == T.endOfFile ||
        corners[3].firstToken.kind == T.endOfFile) {
      return;
    }

    // All tokens must have the same unit.
    for (final side in corners.skip(1)) {
      if (!side.unitSafety.isSafeWith(corners[0].unitSafety)) return;
    }

    // Generate the most minimal representation.
    var tokens = compactTokenQuad(corners[0].firstToken, corners[1].firstToken,
        corners[2].firstToken, corners[3].firstToken, minifyWhitespace);
    final secondTokens = compactTokenQuad(
        corners[0].secondToken,
        corners[1].secondToken,
        corners[2].secondToken,
        corners[3].secondToken,
        minifyWhitespace);
    if (!tokensEqualIgnoringWhitespace(tokens, secondTokens)) {
      tokens = [
        ...tokens,
        Token(
          loc: tokens.last.loc,
          kind: T.delimSlash,
          text: '/',
          whitespace: minifyWhitespace ? 0 : whitespaceBefore | whitespaceAfter,
        ),
        ...secondTokens,
      ];
    }

    // Remove all of the existing declarations.
    var minLoc = 0;
    for (var i = 0; i < corners.length; i++) {
      final loc = rules[corners[i].ruleIndex].loc;
      if (i == 0 || loc < minLoc) minLoc = loc;
      rules[corners[i].ruleIndex] = _removedRule;
    }

    // Insert the combined declaration where the last rule was.
    rules[corners[3].ruleIndex] = Rule(
        minLoc,
        RDeclaration(D.borderRadius, 'border-radius', keyStart, keyEnd, tokens,
            important));
  }
}
