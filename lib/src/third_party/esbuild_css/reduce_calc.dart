// Ported from esbuild v0.28.2 `internal/css_parser/css_reduce_calc.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

part of 'parser.dart';

extension CalcParser on Parser {
  Token tryToReduceCalcExpression(Token token) {
    var term = tryToParseCalcTerm(token.children!);
    if (term != null) {
      final whitespace =
          minifyWhitespace ? 0 : (whitespaceBefore | whitespaceAfter);
      term = term.partiallySimplify();
      var result = term.convertToToken(whitespace);
      if (result != null) {
        if (result.kind == T.openParen) {
          result = result.copyWith(kind: T.function, text: 'calc');
        }
        return result.copyWith(
            loc: token.loc, whitespace: whitespaceBefore | whitespaceAfter);
      }
    }
    return token;
  }
}

/// esbuild `calcTermWithOp` (a Go value type: copied with [copy]).
final class _CalcTermWithOp {
  _CalcTermWithOp(this.data, [this.opLoc = 0]);
  _CalcTerm data;
  int opLoc;

  _CalcTermWithOp copy() => _CalcTermWithOp(data, opLoc);
}

// See: https://www.w3.org/TR/css-values-4/#calc-internal
sealed class _CalcTerm {
  /// Null when the term cannot be converted.
  Token? convertToToken(int whitespace);
  _CalcTerm partiallySimplify();
}

const Token _calcMinus = Token(
    kind: T.delimMinus,
    text: '-',
    whitespace: whitespaceBefore | whitespaceAfter);

final class _CalcSum extends _CalcTerm {
  _CalcSum(this.terms);
  List<_CalcTermWithOp> terms;

  @override
  Token? convertToToken(int whitespace) {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-serialize
    final tokens = <Token>[];

    // ALGORITHM DEVIATION: Avoid parenthesizing product nodes inside sums.
    final first = terms[0].data;
    if (first is _CalcProduct) {
      final token = first.convertToToken(whitespace);
      if (token == null) return null;
      tokens.addAll(token.children!);
    } else {
      final token = first.convertToToken(whitespace);
      if (token == null) return null;
      tokens.add(token);
    }

    for (final term in terms.skip(1)) {
      // If child is a Negate node, append " - " to s, then serialize the
      // Negate's child and append the result to s.
      final data = term.data;
      if (data is _CalcNegate) {
        final token = data.term.data.convertToToken(whitespace);
        if (token == null) return null;
        tokens
          ..add(_calcMinus.copyWith(loc: term.opLoc))
          ..add(token);
        continue;
      }

      // If child is a negative numeric value, append " - " to s, then
      // serialize the negation of child as normal and append the result.
      if (data is _CalcNumeric && data.number < 0) {
        final clone = _CalcNumeric(data.unit, -data.number, data.loc);
        final token = clone.convertToToken(whitespace);
        if (token == null) return null;
        tokens
          ..add(_calcMinus.copyWith(loc: term.opLoc))
          ..add(token);
        continue;
      }

      // Otherwise, append " + " to s, then serialize child and append it.
      tokens.add(Token(
          loc: term.opLoc,
          kind: T.delimPlus,
          text: '+',
          whitespace: whitespaceBefore | whitespaceAfter));

      // ALGORITHM DEVIATION: Avoid parenthesizing product nodes inside sums.
      if (data is _CalcProduct) {
        final token = data.convertToToken(whitespace);
        if (token == null) return null;
        tokens.addAll(token.children!);
      } else {
        final token = data.convertToToken(whitespace);
        if (token == null) return null;
        tokens.add(token);
      }
    }

    return Token(
        loc: tokens[0].loc, kind: T.openParen, text: '(', children: tokens);
  }

  @override
  _CalcTerm partiallySimplify() {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-simplification

    // For each of root's children that are Sum nodes, replace them with
    // their children.
    var terms = <_CalcTermWithOp>[];
    for (final original in this.terms) {
      final term = original.copy();
      term.data = term.data.partiallySimplify();
      final data = term.data;
      if (data is _CalcSum) {
        terms.addAll(data.terms);
      } else {
        terms.add(term);
      }
    }

    // For each set of root's children that are numeric values with identical
    // units, replace them with a single numeric value containing their sum.
    for (var i = 0; i < terms.length; i++) {
      final numeric = terms[i].data;
      if (numeric is _CalcNumeric) {
        var end = i + 1;
        for (var j = end; j < terms.length; j++) {
          final term2 = terms[j];
          final numeric2 = term2.data;
          if (numeric2 is _CalcNumeric &&
              equalFold(numeric2.unit, numeric.unit)) {
            numeric.number += numeric2.number;
          } else {
            terms[end] = term2;
            end++;
          }
        }
        terms = terms.sublist(0, end);
      }
    }

    // If root has only a single child at this point, return the child.
    if (terms.length == 1) return terms[0].data;

    // Otherwise, return root.
    this.terms = terms;
    return this;
  }
}

final class _CalcProduct extends _CalcTerm {
  _CalcProduct(this.terms);
  List<_CalcTermWithOp> terms;

  @override
  Token? convertToToken(int whitespace) {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-serialize
    final tokens = <Token>[];
    final token = terms[0].data.convertToToken(whitespace);
    if (token == null) return null;
    tokens.add(token);

    for (final term in terms.skip(1)) {
      // If child is an Invert node, append " / " to s, then serialize the
      // Invert's child and append the result to s.
      final data = term.data;
      if (data is _CalcInvert) {
        final token = data.term.data.convertToToken(whitespace);
        if (token == null) return null;
        tokens
          ..add(Token(
              loc: term.opLoc,
              kind: T.delimSlash,
              text: '/',
              whitespace: whitespace))
          ..add(token);
        continue;
      }

      // Otherwise, append " * " to s, then serialize child and append it.
      final token = data.convertToToken(whitespace);
      if (token == null) return null;
      tokens
        ..add(Token(
            loc: term.opLoc,
            kind: T.delimAsterisk,
            text: '*',
            whitespace: whitespace))
        ..add(token);
    }

    return Token(
        loc: tokens[0].loc, kind: T.openParen, text: '(', children: tokens);
  }

  @override
  _CalcTerm partiallySimplify() {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-simplification

    // For each of root's children that are Product nodes, replace them with
    // their children.
    var terms = <_CalcTermWithOp>[];
    for (final original in this.terms) {
      final term = original.copy();
      term.data = term.data.partiallySimplify();
      final data = term.data;
      if (data is _CalcProduct) {
        terms.addAll(data.terms);
      } else {
        terms.add(term);
      }
    }

    // If root has multiple children that are numbers (not percentages or
    // dimensions), replace them with a single number containing the product.
    for (var i = 0; i < terms.length; i++) {
      final numeric = terms[i].data;
      if (numeric is _CalcNumeric && numeric.unit == '') {
        var end = i + 1;
        for (var j = end; j < terms.length; j++) {
          final term2 = terms[j];
          final numeric2 = term2.data;
          if (numeric2 is _CalcNumeric && numeric2.unit == '') {
            numeric.number *= numeric2.number;
          } else {
            terms[end] = term2;
            end++;
          }
        }
        terms = terms.sublist(0, end);
        break;
      }
    }

    // If root contains only numeric values whose types multiply to a valid
    // type, return the product. Right now, only handle the case of two
    // numbers, one of which has no unit.
    if (terms.length == 2) {
      final first = terms[0].data;
      final second = terms[1].data;
      if (first is _CalcNumeric && second is _CalcNumeric) {
        if (first.unit == '') {
          second.number *= first.number;
          return second;
        }
        if (second.unit == '') {
          first.number *= second.number;
          return first;
        }
      }
    }

    // ALGORITHM DEVIATION: Divide instead of multiply if the reciprocal is
    // shorter.
    for (var i = 1; i < terms.length; i++) {
      final numeric = terms[i].data;
      if (numeric is _CalcNumeric) {
        final reciprocal = 1 / numeric.number;
        final multiply = floatToStringForCalc(numeric.number);
        if (multiply != null) {
          final divide = floatToStringForCalc(reciprocal);
          if (divide != null && divide.length < multiply.length) {
            numeric.number = reciprocal;
            terms[i].data =
                _CalcInvert(_CalcTermWithOp(numeric, terms[i].opLoc));
          }
        }
      }
    }

    // If root has only a single child at this point, return the child.
    if (terms.length == 1) return terms[0].data;

    // Otherwise, return root.
    this.terms = terms;
    return this;
  }
}

final class _CalcNegate extends _CalcTerm {
  _CalcNegate(this.term);
  _CalcTermWithOp term;

  @override
  Token? convertToToken(int whitespace) {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-serialize
    final token = term.data.convertToToken(whitespace);
    if (token == null) return null;
    return Token(kind: T.openParen, text: '(', children: [
      Token(loc: term.opLoc, kind: T.number, text: '-1'),
      // esbuild uses the slash kind with "*" text here; kept for parity.
      Token(
          loc: term.opLoc,
          kind: T.delimSlash,
          text: '*',
          whitespace: whitespaceBefore | whitespaceAfter),
      token,
    ]);
  }

  @override
  _CalcTerm partiallySimplify() {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-simplification
    term.data = term.data.partiallySimplify();

    // If root's child is a numeric value, return it negated (0 - value).
    final data = term.data;
    if (data is _CalcNumeric) {
      data.number = -data.number;
      return data;
    }

    // If root's child is a Negate node, return the child's child.
    if (data is _CalcNegate) return data.term.data;

    return this;
  }
}

final class _CalcInvert extends _CalcTerm {
  _CalcInvert(this.term);
  _CalcTermWithOp term;

  @override
  Token? convertToToken(int whitespace) {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-serialize
    final token = term.data.convertToToken(whitespace);
    if (token == null) return null;
    return Token(kind: T.openParen, text: '(', children: [
      Token(loc: term.opLoc, kind: T.number, text: '1'),
      Token(
          loc: term.opLoc,
          kind: T.delimSlash,
          text: '/',
          whitespace: whitespaceBefore | whitespaceAfter),
      token,
    ]);
  }

  @override
  _CalcTerm partiallySimplify() {
    // Specification: https://www.w3.org/TR/css-values-4/#calc-simplification
    term.data = term.data.partiallySimplify();

    // If root's child is a number (not a percentage or dimension) return the
    // reciprocal of the child's value.
    final data = term.data;
    if (data is _CalcNumeric && data.unit == '') {
      data.number = 1 / data.number;
      return data;
    }

    // If root's child is an Invert node, return the child's child.
    if (data is _CalcInvert) return data.term.data;

    return this;
  }
}

final class _CalcNumeric extends _CalcTerm {
  _CalcNumeric(this.unit, this.number, this.loc);
  String unit;
  double number;
  int loc;

  @override
  Token? convertToToken(int whitespace) {
    final text = floatToStringForCalc(number);
    if (text == null) return null;
    if (unit == '') return Token(loc: loc, kind: T.number, text: text);
    if (unit == '%') {
      return Token(loc: loc, kind: T.percentage, text: '$text%');
    }
    return Token(
        loc: loc,
        kind: T.dimension,
        text: text + unit,
        unitOffset: text.length);
  }

  @override
  _CalcTerm partiallySimplify() => this;
}

final class _CalcValue extends _CalcTerm {
  _CalcValue(this.token, {this.isInvalidPlusOrMinus = false});
  Token token;
  bool isInvalidPlusOrMinus;

  @override
  Token? convertToToken(int whitespace) => token.withWhitespace(0);

  @override
  _CalcTerm partiallySimplify() => this;
}

/// esbuild `floatToStringForCalc`: null when not exactly representable.
String? floatToStringForCalc(double a) {
  // Handle non-finite cases.
  if (a.isNaN || a.isInfinite) return null;

  // Print the number as a string.
  var text = formatFixed(a, 5);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  if (text.startsWith('0.')) {
    text = text.substring(1);
  } else if (text.startsWith('-0.')) {
    text = '-${text.substring(2)}';
  }

  // Bail if the number is not exactly represented.
  final number = parseGoFloat(text);
  if (number == null || number != a) return null;

  return text;
}

_CalcTerm? tryToParseCalcTerm(List<Token> tokens) {
  // Specification: https://www.w3.org/TR/css-values-4/#calc-internal
  var terms = <_CalcTermWithOp>[];

  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    _CalcTerm term;
    if (token.kind == T.function && equalFold(token.text, 'var')) {
      // Using "var()" should bail because it can expand to any number of
      // tokens.
      return null;
    } else if (token.kind == T.openParen ||
        (token.kind == T.function && equalFold(token.text, 'calc'))) {
      final inner = tryToParseCalcTerm(token.children!);
      if (inner == null) return null;
      term = inner;
    } else if (token.kind == T.number) {
      final number = parseGoFloat(token.text);
      term = number != null
          ? _CalcNumeric('', number, token.loc)
          : _CalcValue(token);
    } else if (token.kind == T.percentage) {
      final number = parseGoFloat(token.percentageValue);
      term = number != null
          ? _CalcNumeric('%', number, token.loc)
          : _CalcValue(token);
    } else if (token.kind == T.dimension) {
      final number = parseGoFloat(token.dimensionValue);
      term = number != null
          ? _CalcNumeric(token.dimensionUnit, number, token.loc)
          : _CalcValue(token);
    } else if (token.kind == T.ident && equalFold(token.text, 'Infinity')) {
      term = _CalcNumeric('', double.infinity, token.loc);
    } else if (token.kind == T.ident && equalFold(token.text, '-Infinity')) {
      term = _CalcNumeric('', double.negativeInfinity, token.loc);
    } else if (token.kind == T.ident && equalFold(token.text, 'NaN')) {
      term = _CalcNumeric('', double.nan, token.loc);
    } else {
      term = _CalcValue(
        token,
        // "In addition, whitespace is required on both sides of the + and -
        // operators. (The * and / operators can be used without white space
        // around them.)"
        isInvalidPlusOrMinus: i > 0 &&
            i + 1 < tokens.length &&
            (token.kind == T.delimPlus || token.kind == T.delimMinus) &&
            (((token.whitespace & whitespaceBefore) == 0 &&
                    (tokens[i - 1].whitespace & whitespaceAfter) == 0) ||
                ((token.whitespace & whitespaceAfter) == 0 &&
                    (tokens[i + 1].whitespace & whitespaceBefore) == 0)),
      );
    }
    terms.add(_CalcTermWithOp(term));
  }

  // Collect children into Product and Invert nodes.
  var first = 1;
  while (first + 1 < terms.length) {
    // If this is a "*" or "/" operator.
    final value = terms[first].data;
    if (value is _CalcValue &&
        (value.token.kind == T.delimAsterisk ||
            value.token.kind == T.delimSlash)) {
      // Scan over the run.
      var last = first;
      while (last + 3 < terms.length) {
        final value = terms[last + 2].data;
        if (value is _CalcValue &&
            (value.token.kind == T.delimAsterisk ||
                value.token.kind == T.delimSlash)) {
          last += 2;
        } else {
          break;
        }
      }

      // Generate a node for the run.
      final productTerms = <_CalcTermWithOp>[];
      final count = (last - first) ~/ 2 + 2;
      for (var i = 0; i < count; i++) {
        final term = terms[first + i * 2 - 1].copy();
        if (i > 0) {
          final op = (terms[first + i * 2 - 2].data as _CalcValue).token;
          term.opLoc = op.loc;
          if (op.kind == T.delimSlash) {
            term.data = _CalcInvert(term.copy());
          }
        }
        productTerms.add(term);
      }

      // Replace the run with a single node.
      terms[first - 1].data = _CalcProduct(productTerms);
      terms = [...terms.sublist(0, first), ...terms.sublist(last + 2)];
      continue;
    }

    first++;
  }

  // Collect children into Sum and Negate nodes.
  first = 1;
  while (first + 1 < terms.length) {
    // If this is a "+" or "-" operator.
    final value = terms[first].data;
    if (value is _CalcValue &&
        !value.isInvalidPlusOrMinus &&
        (value.token.kind == T.delimPlus || value.token.kind == T.delimMinus)) {
      // Scan over the run.
      var last = first;
      while (last + 3 < terms.length) {
        final value = terms[last + 2].data;
        if (value is _CalcValue &&
            !value.isInvalidPlusOrMinus &&
            (value.token.kind == T.delimPlus ||
                value.token.kind == T.delimMinus)) {
          last += 2;
        } else {
          break;
        }
      }

      // Generate a node for the run.
      final sumTerms = <_CalcTermWithOp>[];
      final count = (last - first) ~/ 2 + 2;
      for (var i = 0; i < count; i++) {
        final term = terms[first + i * 2 - 1].copy();
        if (i > 0) {
          final op = (terms[first + i * 2 - 2].data as _CalcValue).token;
          term.opLoc = op.loc;
          if (op.kind == T.delimMinus) {
            term.data = _CalcNegate(term.copy());
          }
        }
        sumTerms.add(term);
      }

      // Replace the run with a single node.
      terms[first - 1].data = _CalcSum(sumTerms);
      terms = [...terms.sublist(0, first), ...terms.sublist(last + 2)];
      continue;
    }

    first++;
  }

  // This only succeeds if everything reduces to a single term.
  if (terms.length == 1) return terms[0].data;
  return null;
}
