// Ported from esbuild v0.28.2 `internal/css_parser/css_decls_box.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

const int boxTop = 0;
const int boxRight = 1;
const int boxBottom = 2;
const int boxLeft = 3;

const Token _missingToken = Token(kind: T.endOfFile);

final class BoxSide {
  BoxSide(this.token, this.unitSafety, this.ruleIndex,
      {this.wasSingleRule = false});

  /// esbuild's zero value: no token yet.
  BoxSide.empty()
      : token = _missingToken,
        unitSafety = UnitSafetyTracker(),
        ruleIndex = 0,
        wasSingleRule = false;

  final Token token;
  final UnitSafetyTracker unitSafety;

  /// The index of the originating rule in the rules array.
  final int ruleIndex;

  /// True if the originating rule was just for this side.
  final bool wasSingleRule;
}

final class BoxTracker {
  BoxTracker(this.key, this.keyText, {required this.allowAuto});

  final String keyText;
  List<BoxSide> sides = _emptySides();

  /// If true, allow the "auto" keyword.
  final bool allowAuto;

  /// True if all active rules were flagged as "!important".
  bool important = false;
  final int key;

  static List<BoxSide> _emptySides() =>
      [BoxSide.empty(), BoxSide.empty(), BoxSide.empty(), BoxSide.empty()];

  void updateSide(List<Rule> rules, int side, BoxSide newSide) {
    final old = sides[side];
    if (old.token.kind != T.endOfFile &&
        (!newSide.wasSingleRule || old.wasSingleRule) &&
        old.unitSafety.status == unitSafe &&
        newSide.unitSafety.status == unitSafe) {
      rules[old.ruleIndex] = _removedRule;
    }
    sides[side] = newSide;
  }

  void mangleSides(List<Rule> rules, RDeclaration decl, bool minifyWhitespace) {
    // Reset if we see a change in the "!important" flag.
    if (important != decl.important) {
      sides = _emptySides();
      important = decl.important;
    }

    final allowedIdent = allowAuto ? 'auto' : '';
    final quad = expandTokenQuad(decl.value, allowedIdent);
    if (quad != null) {
      // Use a single tracker for the whole rule.
      final unitSafety = UnitSafetyTracker();
      for (final t in quad) {
        if (!allowAuto || T.isNumeric(t.kind)) unitSafety.includeUnitOf(t);
      }
      for (var side = 0; side < 4; side++) {
        var t = quad[side];
        if (unitSafety.status == unitSafe) {
          t = t.turnLengthIntoNumberIfZero() ?? t;
        }
        updateSide(rules, side, BoxSide(t, unitSafety, rules.length - 1));
      }
      compactRules(rules, decl.keyStart, decl.keyEnd, minifyWhitespace);
    } else {
      sides = _emptySides();
    }
  }

  void mangleSide(
      List<Rule> rules, RDeclaration decl, bool minifyWhitespace, int side) {
    // Reset if we see a change in the "!important" flag.
    if (important != decl.important) {
      sides = _emptySides();
      important = decl.important;
    }

    final tokens = decl.value;
    if (tokens.length == 1) {
      var t = tokens[0];
      if (T.isNumeric(t.kind) ||
          (t.kind == T.ident && allowAuto && equalFold(t.text, 'auto'))) {
        final unitSafety = UnitSafetyTracker();
        if (!allowAuto || T.isNumeric(t.kind)) unitSafety.includeUnitOf(t);
        if (unitSafety.status == unitSafe) {
          final zero = t.turnLengthIntoNumberIfZero();
          if (zero != null) {
            t = zero;
            tokens[0] = t;
          }
        }
        updateSide(rules, side,
            BoxSide(t, unitSafety, rules.length - 1, wasSingleRule: true));
        compactRules(rules, decl.keyStart, decl.keyEnd, minifyWhitespace);
        return;
      }
    }

    sides = _emptySides();
  }

  void compactRules(
      List<Rule> rules, int keyStart, int keyEnd, bool minifyWhitespace) {
    // Don't compact if the shorthand form is unsupported.
    if (key == D.unknown) return;

    // All tokens must be present.
    if (sides[0].token.kind == T.endOfFile ||
        sides[1].token.kind == T.endOfFile ||
        sides[2].token.kind == T.endOfFile ||
        sides[3].token.kind == T.endOfFile) {
      return;
    }

    // All tokens must have the same unit.
    for (final side in sides.skip(1)) {
      if (!side.unitSafety.isSafeWith(sides[0].unitSafety)) return;
    }

    // Generate the most minimal representation.
    final tokens = compactTokenQuad(sides[0].token, sides[1].token,
        sides[2].token, sides[3].token, minifyWhitespace);

    // Remove all of the existing declarations.
    var minLoc = 0;
    for (var i = 0; i < sides.length; i++) {
      final loc = rules[sides[i].ruleIndex].loc;
      if (i == 0 || loc < minLoc) minLoc = loc;
      rules[sides[i].ruleIndex] = _removedRule;
    }

    // Insert the combined declaration where the last rule was.
    rules[sides[3].ruleIndex] = Rule(minLoc,
        RDeclaration(key, keyText, keyStart, keyEnd, tokens, important));
  }
}

// Unit safety statuses.
const int unitSafe = 0; // "margin: 0 1px 2cm 3%;"
const int unitUnsafeSingle = 1; // "margin: 0 1vw 2vw 3vw;"
const int unitUnsafeMixed = 2; // "margin: 0 1vw 2vh 3ch;"

/// We can only compact rules together if they have the same unit safety
/// level, so that browsers can't treat some of the original rules as valid
/// and others as invalid.
final class UnitSafetyTracker {
  String unit = '';
  int status = unitSafe;

  bool isSafeWith(UnitSafetyTracker b) =>
      status == b.status &&
      status != unitUnsafeMixed &&
      (status != unitUnsafeSingle || unit == b.unit);

  void includeUnitOf(Token token) {
    switch (token.kind) {
      case T.number:
        if (token.text == '0') return;

      case T.percentage:
        return;

      case T.dimension:
        if (token.dimensionUnitIsSafeLength) return;
        final unit = token.dimensionUnit;
        if (status == unitSafe) {
          status = unitUnsafeSingle;
          this.unit = unit;
          return;
        } else if (status == unitUnsafeSingle && this.unit == unit) {
          return;
        }
    }

    status = unitUnsafeMixed;
  }
}
