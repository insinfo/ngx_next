// Ported from esbuild v0.28.2 `internal/css_ast/css_ast.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// Differences from esbuild, all consequences of minifying one stylesheet at a
// time (no bundling, no CSS modules):
//
// * Equality checks never cross files, so the `CrossFileEqualityCheck`
//   parameter is gone (esbuild passes `nil` within one file).
// * A symbol reference is the index of the symbol in [CssAst.symbols].
//
// Go value semantics are preserved by making [Token] and [Rule] immutable
// (mutations become copies) and by cloning selectors where esbuild copies
// them. A token's `children` list is shared between copies exactly like the
// `*[]Token` pointer in esbuild.

import 'lexer.dart';

/// Whitespace flags (esbuild `css_ast.WhitespaceFlags`).
const int whitespaceBefore = 1;
const int whitespaceAfter = 2;

/// esbuild `ast.LocRef` for a CSS symbol.
final class LocRef {
  const LocRef(this.loc, this.ref);
  final int loc;
  final int ref;
}

/// A CSS symbol (a global name: no CSS modules here).
final class CssSymbol {
  CssSymbol(this.originalName);
  final String originalName;
  int useCountEstimate = 0;
}

/// An `@import` or `url()` record. The printer prints [path] as is.
final class ImportRecord {
  ImportRecord(this.path, this.start, this.end,
      {this.isUrl = false, this.isUnused = false});
  String path;
  final int start;
  final int end;

  /// Whether this is a `url()` token, else an `@import` rule.
  final bool isUrl;

  /// Whether this is a `url()` that does not load anything (in the prelude
  /// of an at-rule).
  final bool isUnused;

  /// Whether a `url()` is printed with quotes: [path] is the one of a file
  /// in the output (which esbuild does not know yet when it prints it).
  bool isQuoted = false;
}

final class CssAst {
  CssAst(this.rules, this.symbols, this.importRecords, this.sourceMapComment,
      this.approximateLineCount, this.layersPreImport, this.layersPostImport);

  final List<Rule> rules;
  final List<CssSymbol> symbols;
  final List<ImportRecord> importRecords;
  final String? sourceMapComment;
  final int approximateLineCount;
  final List<List<String>> layersPreImport;
  final List<List<String>> layersPostImport;
}

/// The import records of the bundle while rules of two files are compared
/// (esbuild `CrossFileEqualityCheck`); null within one file.
List<ImportRecord>? crossFileImportRecords;

const Object _keep = Object();

final class Token {
  const Token({
    required this.kind,
    this.text = '',
    this.loc = 0,
    this.children,
    this.payloadIndex = 0,
    this.unitOffset = 0,
    this.whitespace = 0,
  });

  /// Contains the child tokens for component values that are simple blocks:
  /// `(`, `{`, `[`, or function tokens. The closing token is implicit.
  final List<Token>? children;

  /// The raw contents of the token most of the time, but the decoded string
  /// contents for string tokens.
  final String text;

  /// The source location at the start of the token.
  final int loc;

  /// For URL tokens: the import record index. For symbol tokens: the symbol.
  final int payloadIndex;

  /// The division between the number and the unit for dimension tokens.
  final int unitOffset;

  final int kind;

  /// [whitespaceBefore] and/or [whitespaceAfter].
  final int whitespace;

  Token copyWith({
    int? kind,
    String? text,
    int? loc,
    Object? children = _keep,
    int? payloadIndex,
    int? unitOffset,
    int? whitespace,
  }) =>
      Token(
        kind: kind ?? this.kind,
        text: text ?? this.text,
        loc: loc ?? this.loc,
        children: identical(children, _keep)
            ? this.children
            : children as List<Token>?,
        payloadIndex: payloadIndex ?? this.payloadIndex,
        unitOffset: unitOffset ?? this.unitOffset,
        whitespace: whitespace ?? this.whitespace,
      );

  Token withWhitespace(int whitespace) =>
      whitespace == this.whitespace ? this : copyWith(whitespace: whitespace);

  bool equal(Token b) {
    if (kind == b.kind && text == b.text && whitespace == b.whitespace) {
      // URLs and symbols compare by their payload within one file. Between
      // files, the URLs themselves are compared.
      if (kind == T.url && payloadIndex != b.payloadIndex) {
        final records = crossFileImportRecords;
        if (records == null ||
            records[payloadIndex].path != records[b.payloadIndex].path) {
          return false;
        }
      }
      if (kind == T.symbol && payloadIndex != b.payloadIndex) return false;
      final ac = children;
      final bc = b.children;
      if (ac == null && bc == null) return true;
      if (ac != null && bc != null && tokensEqual(ac, bc)) return true;
    }
    return false;
  }

  bool equalIgnoringWhitespace(Token b) {
    if (kind == b.kind && text == b.text && payloadIndex == b.payloadIndex) {
      final ac = children;
      final bc = b.children;
      if (ac == null && bc == null) return true;
      if (ac != null && bc != null && tokensEqualIgnoringWhitespace(ac, bc)) {
        return true;
      }
    }
    return false;
  }

  /// esbuild `NumberOrFractionForPercentage`; null when not a number.
  double? numberOrFractionForPercentage(
      double percentReferenceRange, int flags) {
    switch (kind) {
      case T.number:
        return parseGoFloat(text);
      case T.percentage:
        final f = parseGoFloat(percentageValue);
        if (f == null) return null;
        if ((flags & allowPercentageBelow0) == 0 && f < 0) return 0;
        if ((flags & allowPercentageAbove100) == 0 && f > 100) {
          return percentReferenceRange;
        }
        return f / 100 * percentReferenceRange;
    }
    return null;
  }

  double? clampedFractionForPercentage() {
    if (kind == T.percentage) {
      final f = parseGoFloat(percentageValue);
      if (f == null) return null;
      if (f < 0) return 0;
      if (f > 100) return 1;
      return f / 100;
    }
    return null;
  }

  /// esbuild `TurnLengthIntoNumberIfZero`: the converted token, or null.
  Token? turnLengthIntoNumberIfZero() {
    if (kind == T.dimension && dimensionValue == '0') {
      return copyWith(kind: T.number, text: '0');
    }
    return null;
  }

  Token? turnLengthOrPercentageIntoNumberIfZero() {
    if (kind == T.percentage && percentageValue == '0') {
      return copyWith(kind: T.number, text: '0');
    }
    return turnLengthIntoNumberIfZero();
  }

  String get percentageValue => text.substring(0, text.length - 1);
  String get dimensionValue => text.substring(0, unitOffset);
  String get dimensionUnit => text.substring(unitOffset);

  bool get dimensionUnitIsSafeLength {
    switch (dimensionUnit.toLowerCase()) {
      // These units can be reasonably expected to be supported everywhere.
      case 'cm' || 'em' || 'in' || 'mm' || 'pc' || 'pt' || 'px':
        return true;
    }
    return false;
  }

  bool get isZero => kind == T.number && text == '0';
  bool get isOne => kind == T.number && text == '1';

  bool get isAngle {
    if (kind == T.dimension) {
      final unit = dimensionUnit.toLowerCase();
      return unit == 'deg' || unit == 'grad' || unit == 'rad' || unit == 'turn';
    }
    return false;
  }

  @override
  String toString() => 'Token(${T.name(kind)}, "$text"'
      '${children == null ? '' : ', $children'}, ws=$whitespace)';
}

/// Percentage flags.
const int allowPercentageBelow0 = 1;
const int allowPercentageAbove100 = 2;
const int allowAnyPercentage = allowPercentageBelow0 | allowPercentageAbove100;

/// Parses a float like Go's `strconv.ParseFloat(s, 64)`: null on error.
double? parseGoFloat(String s) {
  if (s.isEmpty) return null;
  // Go accepts a leading '+', "Inf", "NaN", hex floats and underscores only
  // with a base prefix; CSS numeric tokens never contain those forms except
  // the sign, which Dart also accepts.
  final c = s.codeUnitAt(0);
  if (c != 0x2B && c != 0x2D && c != 0x2E && (c < 0x30 || c > 0x39)) {
    // "inf", "infinity", "nan" (case-insensitive) parse in Go.
    final lower = s.toLowerCase();
    if (lower == 'inf' || lower == 'infinity') return double.infinity;
    if (lower == 'nan') return double.nan;
    return null;
  }
  final value = double.tryParse(s);
  // Go reports a range error (and esbuild treats the number as invalid) when
  // a finite literal overflows to infinity.
  if (value == null || value.isInfinite) return null;
  return value;
}

bool tokensEqual(List<Token> a, List<Token> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!a[i].equal(b[i])) return false;
  }
  return true;
}

bool tokensEqualIgnoringWhitespace(List<Token> a, List<Token> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!a[i].equalIgnoringWhitespace(b[i])) return false;
  }
  return true;
}

bool tokensAreCommaSeparated(List<Token> tokens) {
  final n = tokens.length;
  if ((n & 1) != 0) {
    for (var i = 1; i < n; i += 2) {
      if (tokens[i].kind != T.comma) return false;
    }
    return true;
  }
  return false;
}

List<Token> cloneTokensWithoutImportRecords(List<Token> tokensIn) {
  final out = <Token>[];
  for (var t in tokensIn) {
    final children = t.children;
    if (children != null) {
      t = t.copyWith(children: cloneTokensWithoutImportRecords(children));
    }
    out.add(t);
  }
  return out;
}

// --- Hashing (esbuild `helpers.HashCombine`, 32-bit) ---

int hashCombine(int seed, int hash) =>
    (seed ^ ((hash + 0x9e3779b9 + (seed << 6) + (seed >> 2)) & 0xFFFFFFFF)) &
    0xFFFFFFFF;

/// esbuild's `HashCombineString`, on Dart's string hash (computed natively
/// and cached by the VM): hashes only bucket rules for duplicate detection,
/// which compares them for equality, so the hash function does not change
/// the output.
int hashCombineString(int seed, String text) => hashCombine(hashCombine(seed, text.length), text.hashCode & 0xFFFFFFFF);

int hashTokens(int hash, List<Token> tokens) {
  hash = hashCombine(hash, tokens.length);
  for (final t in tokens) {
    hash = hashCombine(hash, t.kind);
    if (t.kind != T.url) hash = hashCombineString(hash, t.text);
    final children = t.children;
    if (children != null) hash = hashTokens(hash, children);
  }
  return hash;
}

// --- Rules ---

/// [Rule.loc] of a rule made by the linker from the conditions of an
/// `@import`: its prelude is in the file that has the `@import`, not in the
/// one whose rules it wraps. It is printed without source mappings (esbuild
/// takes its offsets as ones of the wrapped file).
const int importConditionsLoc = -1;

final class Rule {
  const Rule(this.loc, this.data);
  final int loc;
  final R data;
}

sealed class R {
  bool equal(R rule);

  /// The hash, or null when this rule must never be deduplicated.
  int? hash();
}

bool rulesEqual(List<Rule> a, List<Rule> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!a[i].data.equal(b[i].data)) return false;
  }
  return true;
}

int hashRules(int hash, List<Rule> rules) {
  hash = hashCombine(hash, rules.length);
  for (final child in rules) {
    hash = hashCombine(hash, child.data.hash() ?? 0);
  }
  return hash;
}

bool _equalFoldAscii(String a, String b) => equalFold(a, b);

/// Go `strings.EqualFold` (Unicode simple case folding).
bool equalFold(String a, String b) {
  if (identical(a, b)) return true;
  // ASCII fast path.
  final n = a.length < b.length ? a.length : b.length;
  var i = 0;
  for (; i < n; i++) {
    final ca = a.codeUnitAt(i);
    final cb = b.codeUnitAt(i);
    if (ca >= 0x80 || cb >= 0x80) break;
    if (ca == cb) continue;
    final la = (ca >= 0x41 && ca <= 0x5A) ? ca + 32 : ca;
    final lb = (cb >= 0x41 && cb <= 0x5A) ? cb + 32 : cb;
    if (la != lb) return false;
  }
  if (i == a.length && i == b.length) return true;
  return _equalFoldRunes(i == 0 ? a : a.substring(i), i == 0 ? b : b.substring(i));
}

bool _equalFoldRunes(String a, String b) {
  final ar = a.runes.iterator;
  final br = b.runes.iterator;
  while (true) {
    final ha = ar.moveNext();
    final hb = br.moveNext();
    if (!ha || !hb) return ha == hb;
    final ca = ar.current;
    final cb = br.current;
    if (ca == cb) continue;
    if (_foldEquals(ca, cb)) continue;
    return false;
  }
}

bool _foldEquals(int a, int b) {
  if (a < 0x80 && b < 0x80) {
    final la = (a >= 0x41 && a <= 0x5A) ? a + 32 : a;
    final lb = (b >= 0x41 && b <= 0x5A) ? b + 32 : b;
    return la == lb;
  }
  // The only non-ASCII runes whose fold orbit contains ASCII letters.
  int canon(int c) {
    if (c == 0x212A) return 0x6B; // KELVIN SIGN -> k
    if (c == 0x017F) return 0x73; // LATIN SMALL LETTER LONG S -> s
    if (c >= 0x41 && c <= 0x5A) return c + 32;
    return c;
  }

  final ca = canon(a);
  final cb = canon(b);
  if (ca == cb) return true;
  if (ca < 0x80 || cb < 0x80) return false;
  final sa = String.fromCharCode(ca);
  final sb = String.fromCharCode(cb);
  return sa.toLowerCase() == sb.toLowerCase() ||
      sa.toUpperCase() == sb.toUpperCase();
}

final class RAtCharset extends R {
  RAtCharset(this.encoding);
  final String encoding;

  @override
  bool equal(R rule) => rule is RAtCharset && encoding == rule.encoding;

  @override
  int? hash() => hashCombineString(1, encoding);
}

final class ImportConditions {
  ImportConditions(
      {this.queries = const [],
      this.layers = const [],
      this.supports = const []});

  List<MediaQuery> queries;

  /// Zero or one tokens.
  List<Token> layers;

  /// Zero or one tokens.
  List<Token> supports;
}

final class RAtImport extends R {
  RAtImport(this.importRecordIndex, this.importConditions);
  final ImportConditions? importConditions;
  final int importRecordIndex;

  @override
  bool equal(R rule) => false;

  @override
  int? hash() => null;
}

final class KeyframeBlock {
  KeyframeBlock(this.selectors, this.rules, this.loc, this.closeBraceLoc);
  List<String> selectors;
  List<Rule> rules;
  final int loc;
  final int closeBraceLoc;
}

final class RAtKeyframes extends R {
  RAtKeyframes(this.atToken, this.name, this.blocks, this.closeBraceLoc);
  String atToken;
  LocRef name;
  List<KeyframeBlock> blocks;
  int closeBraceLoc;

  @override
  bool equal(R rule) {
    final b = rule;
    if (b is RAtKeyframes &&
        _equalFoldAscii(atToken, b.atToken) &&
        name.ref == b.name.ref &&
        blocks.length == b.blocks.length) {
      for (var i = 0; i < blocks.length; i++) {
        final ai = blocks[i];
        final bi = b.blocks[i];
        if (ai.selectors.length != bi.selectors.length) return false;
        for (var j = 0; j < ai.selectors.length; j++) {
          if (ai.selectors[j] != bi.selectors[j]) return false;
        }
        if (!rulesEqual(ai.rules, bi.rules)) return false;
      }
      return true;
    }
    return false;
  }

  @override
  int? hash() {
    var hash = 2;
    hash = hashCombineString(hash, atToken);
    hash = hashCombine(hash, blocks.length);
    for (final block in blocks) {
      hash = hashCombine(hash, block.selectors.length);
      for (final sel in block.selectors) {
        hash = hashCombineString(hash, sel);
      }
      hash = hashRules(hash, block.rules);
    }
    return hash;
  }
}

final class RKnownAt extends R {
  RKnownAt(this.atToken, this.prelude, this.rules, this.closeBraceLoc);
  String atToken;
  List<Token> prelude;

  /// Null for a block-less rule (`@layer a;`-like known rules).
  List<Rule>? rules;
  int closeBraceLoc;

  @override
  bool equal(R rule) =>
      rule is RKnownAt &&
      _equalFoldAscii(atToken, rule.atToken) &&
      tokensEqual(prelude, rule.prelude) &&
      rulesEqual(rules ?? const [], rule.rules ?? const []);

  @override
  int? hash() {
    var hash = 3;
    hash = hashCombineString(hash, atToken);
    hash = hashTokens(hash, prelude);
    hash = hashRules(hash, rules ?? const []);
    return hash;
  }
}

final class RUnknownAt extends R {
  RUnknownAt(this.atToken, this.prelude, this.block);
  String atToken;
  List<Token> prelude;

  /// Null when the rule ends with a semicolon.
  List<Token>? block;

  @override
  bool equal(R rule) =>
      rule is RUnknownAt &&
      _equalFoldAscii(atToken, rule.atToken) &&
      tokensEqual(prelude, rule.prelude) &&
      tokensEqual(block ?? const [], rule.block ?? const []);

  @override
  int? hash() {
    var hash = 4;
    hash = hashCombineString(hash, atToken);
    hash = hashTokens(hash, prelude);
    hash = hashTokens(hash, block ?? const []);
    return hash;
  }
}

final class RSelector extends R {
  RSelector(this.selectors, this.rules, this.closeBraceLoc);
  List<ComplexSelector> selectors;
  List<Rule> rules;
  int closeBraceLoc;

  @override
  bool equal(R rule) =>
      rule is RSelector &&
      complexSelectorsEqual(selectors, rule.selectors) &&
      rulesEqual(rules, rule.rules);

  @override
  int? hash() {
    var hash = 5;
    hash = hashCombine(hash, selectors.length);
    hash = hashComplexSelectors(hash, selectors);
    hash = hashRules(hash, rules);
    return hash;
  }
}

final class RQualified extends R {
  RQualified(this.prelude, this.rules, this.closeBraceLoc);
  List<Token> prelude;
  List<Rule> rules;
  int closeBraceLoc;

  @override
  bool equal(R rule) =>
      rule is RQualified &&
      tokensEqual(prelude, rule.prelude) &&
      rulesEqual(rules, rule.rules);

  @override
  int? hash() {
    var hash = 6;
    hash = hashTokens(hash, prelude);
    hash = hashRules(hash, rules);
    return hash;
  }
}

final class RDeclaration extends R {
  RDeclaration(this.key, this.keyText, this.keyStart, this.keyEnd, this.value,
      this.important);

  /// A [D] kind; compare using this instead of [keyText] for speed.
  int key;
  String keyText;
  int keyStart;
  int keyEnd;
  List<Token> value;
  bool important;

  @override
  bool equal(R rule) =>
      rule is RDeclaration &&
      keyText == rule.keyText &&
      tokensEqual(value, rule.value) &&
      important == rule.important;

  @override
  int? hash() {
    int hash;
    if (key == 0) {
      hash = important ? 7 : 8;
      hash = hashCombineString(hash, keyText);
    } else {
      hash = important ? 9 : 10;
      hash = hashCombine(hash, key);
    }
    return hashTokens(hash, value);
  }
}

final class RBadDeclaration extends R {
  RBadDeclaration(this.tokens);
  List<Token> tokens;

  @override
  bool equal(R rule) =>
      rule is RBadDeclaration && tokensEqual(tokens, rule.tokens);

  @override
  int? hash() => hashTokens(7, tokens);
}

final class RComment extends R {
  RComment(this.text);
  final String text;

  @override
  bool equal(R rule) => rule is RComment && text == rule.text;

  @override
  int? hash() => hashCombineString(8, text);
}

final class RAtLayer extends R {
  RAtLayer(this.names, this.rules, this.closeBraceLoc);
  List<List<String>> names;

  /// Null for `@layer a, b;`.
  List<Rule>? rules;
  int closeBraceLoc;

  @override
  bool equal(R rule) {
    // esbuild v0.28.2 always returns false here (the success path falls
    // through to `return false`); kept for output parity.
    return false;
  }

  @override
  int? hash() {
    var hash = 9;
    hash = hashCombine(hash, names.length);
    for (final parts in names) {
      hash = hashCombine(hash, parts.length);
      for (final part in parts) {
        hash = hashCombineString(hash, part);
      }
    }
    return hashRules(hash, rules ?? const []);
  }
}

final class RAtMedia extends R {
  RAtMedia(this.queries, this.rules, this.closeBraceLoc);
  List<MediaQuery> queries;
  List<Rule> rules;
  int closeBraceLoc;

  @override
  bool equal(R rule) =>
      rule is RAtMedia &&
      mediaQueriesEqual(queries, rule.queries) &&
      rulesEqual(rules, rule.rules);

  @override
  int? hash() {
    var hash = 10;
    hash = hashMediaQueries(hash, queries);
    return hashRules(hash, rules);
  }
}

final class RAtScope extends R {
  RAtScope(this.start, this.end, this.rules, this.closeBraceLoc);
  List<ComplexSelector>? start;
  List<ComplexSelector>? end;
  List<Rule> rules;
  int closeBraceLoc;

  @override
  bool equal(R rule) =>
      rule is RAtScope &&
      complexSelectorsEqual(start ?? const [], rule.start ?? const []) &&
      complexSelectorsEqual(end ?? const [], rule.end ?? const []) &&
      rulesEqual(rules, rule.rules);

  @override
  int? hash() {
    var hash = 11;
    hash = hashComplexSelectors(hash, start ?? const []);
    hash = hashComplexSelectors(hash, end ?? const []);
    return hashRules(hash, rules);
  }
}

// --- Media queries ---

final class MediaQuery {
  const MediaQuery(this.loc, this.data);
  final int loc;
  final MQ data;
}

sealed class MQ {
  bool equal(MQ query);
  bool equalIgnoringWhitespace(MQ query);
  int hash();
}

bool mediaQueriesEqual(List<MediaQuery> a, List<MediaQuery> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!a[i].data.equal(b[i].data)) return false;
  }
  return true;
}

bool mediaQueriesEqualIgnoringWhitespace(
    List<MediaQuery> a, List<MediaQuery> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!a[i].data.equalIgnoringWhitespace(b[i].data)) return false;
  }
  return true;
}

int hashMediaQueries(int hash, List<MediaQuery> queries) {
  hash = hashCombine(hash, queries.length);
  for (final q in queries) {
    hash = hashCombine(hash, q.data.hash());
  }
  return hash;
}

/// Media query type operators.
const int mqTypeOpNone = 0;
const int mqTypeOpNot = 1;
const int mqTypeOpOnly = 2;

final class MQType extends MQ {
  MQType(this.op, this.type, this.andOrNull);
  int op;
  String type;
  MediaQuery? andOrNull;

  @override
  bool equal(MQ query) {
    final p = query;
    if (p is MQType && op == p.op && type == p.type) {
      final a = andOrNull;
      final b = p.andOrNull;
      return (a == null && b == null) ||
          (a != null && b != null && a.data.equal(b.data));
    }
    return false;
  }

  @override
  bool equalIgnoringWhitespace(MQ query) {
    final p = query;
    if (p is MQType && op == p.op && type == p.type) {
      final a = andOrNull;
      final b = p.andOrNull;
      return (a == null && b == null) ||
          (a != null && b != null && a.data.equalIgnoringWhitespace(b.data));
    }
    return false;
  }

  @override
  int hash() {
    var hash = 0;
    hash = hashCombine(hash, op);
    hash = hashCombineString(hash, type);
    final a = andOrNull;
    if (a != null) hash = hashCombine(hash, a.data.hash());
    return hash;
  }
}

final class MQNot extends MQ {
  MQNot(this.inner);
  MediaQuery inner;

  @override
  bool equal(MQ query) => query is MQNot && inner.data.equal(query.inner.data);

  @override
  bool equalIgnoringWhitespace(MQ query) =>
      query is MQNot && inner.data.equalIgnoringWhitespace(query.inner.data);

  @override
  int hash() => hashCombine(1, inner.data.hash());
}

const int mqBinaryOpAnd = 0;
const int mqBinaryOpOr = 1;

final class MQBinary extends MQ {
  MQBinary(this.op, this.terms);
  int op;
  List<MediaQuery> terms;

  @override
  bool equal(MQ query) =>
      query is MQBinary &&
      op == query.op &&
      mediaQueriesEqual(terms, query.terms);

  @override
  bool equalIgnoringWhitespace(MQ query) =>
      query is MQBinary &&
      op == query.op &&
      mediaQueriesEqualIgnoringWhitespace(terms, query.terms);

  @override
  int hash() {
    var hash = 2;
    hash = hashCombine(hash, op);
    return hashMediaQueries(hash, terms);
  }
}

final class MQArbitraryTokens extends MQ {
  MQArbitraryTokens(this.tokens);
  List<Token> tokens;

  @override
  bool equal(MQ query) =>
      query is MQArbitraryTokens && tokensEqual(tokens, query.tokens);

  @override
  bool equalIgnoringWhitespace(MQ query) =>
      query is MQArbitraryTokens &&
      tokensEqualIgnoringWhitespace(tokens, query.tokens);

  @override
  int hash() => hashTokens(3, tokens);
}

final class MQPlainOrBoolean extends MQ {
  MQPlainOrBoolean(this.name, this.valueOrNull);
  String name;
  List<Token>? valueOrNull;

  @override
  bool equal(MQ query) =>
      query is MQPlainOrBoolean &&
      name == query.name &&
      tokensEqual(valueOrNull ?? const [], query.valueOrNull ?? const []);

  @override
  bool equalIgnoringWhitespace(MQ query) =>
      query is MQPlainOrBoolean &&
      name == query.name &&
      tokensEqualIgnoringWhitespace(
          valueOrNull ?? const [], query.valueOrNull ?? const []);

  @override
  int hash() {
    var hash = 4;
    hash = hashCombineString(hash, name);
    return hashTokens(hash, valueOrNull ?? const []);
  }
}

/// Media query range comparisons (esbuild `MQCmp`).
abstract final class MQCmp {
  static const int none = 0;
  static const int eq = 1;
  static const int lt = 2;
  static const int le = 3;
  static const int gt = 4;
  static const int ge = 5;

  static String string(int cmp) => switch (cmp) {
        lt => '<',
        le => '<=',
        gt => '>',
        ge => '>=',
        _ => '=',
      };

  static int dir(int cmp) => switch (cmp) {
        lt || le => -1,
        gt || ge => 1,
        _ => 0,
      };

  static int flip(int cmp) => switch (cmp) {
        lt => ge,
        le => gt,
        gt => le,
        ge => lt,
        _ => cmp,
      };

  static int reverse(int cmp) => switch (cmp) {
        lt => gt,
        le => ge,
        gt => lt,
        ge => le,
        _ => cmp,
      };
}

final class MQRange extends MQ {
  MQRange(this.before, this.beforeCmp, this.name, this.nameLoc, this.afterCmp,
      this.after);
  List<Token> before;
  String name;
  List<Token> after;
  int nameLoc;
  int beforeCmp;
  int afterCmp;

  @override
  bool equal(MQ query) =>
      query is MQRange &&
      beforeCmp == query.beforeCmp &&
      afterCmp == query.afterCmp &&
      name == query.name &&
      tokensEqual(before, query.before) &&
      tokensEqual(after, query.after);

  @override
  bool equalIgnoringWhitespace(MQ query) =>
      query is MQRange &&
      beforeCmp == query.beforeCmp &&
      afterCmp == query.afterCmp &&
      name == query.name &&
      tokensEqualIgnoringWhitespace(before, query.before) &&
      tokensEqualIgnoringWhitespace(after, query.after);

  @override
  int hash() {
    var hash = 5;
    hash = hashTokens(hash, before);
    hash = hashCombine(hash, beforeCmp);
    hash = hashCombineString(hash, name);
    hash = hashCombine(hash, afterCmp);
    return hashTokens(hash, after);
  }
}

// --- Selectors ---

final class ComplexSelector {
  ComplexSelector(this.selectors);
  List<CompoundSelector> selectors;

  ComplexSelector clone() =>
      ComplexSelector([for (final s in selectors) s.clone()]);

  bool containsNestingCombinator() {
    for (final inner in selectors) {
      if (inner.nestingSelectorLocs.isNotEmpty) return true;
      for (final ss in inner.subclassSelectors) {
        final data = ss.data;
        if (data is SSPseudoClassWithSelectorList) {
          for (final nested in data.selectors) {
            if (nested.containsNestingCombinator()) return true;
          }
        }
      }
    }
    return false;
  }

  bool isRelative() {
    if (selectors[0].combinator.byte == 0 && containsNestingCombinator()) {
      return false;
    }
    return true;
  }

  bool usesPseudoElement() {
    for (final sel in selectors) {
      for (final ss in sel.subclassSelectors) {
        final c = ss.data;
        if (c is SSPseudoClass) {
          if (c.isElement) return true;
          switch (c.name) {
            case 'before' || 'after' || 'first-line' || 'first-letter':
              return true;
          }
        }
      }
    }
    return false;
  }

  bool equal(ComplexSelector b) {
    if (selectors.length != b.selectors.length) return false;
    for (var i = 0; i < selectors.length; i++) {
      final ai = selectors[i];
      final bi = b.selectors[i];
      if (ai.nestingSelectorLocs.length != bi.nestingSelectorLocs.length ||
          ai.combinator.byte != bi.combinator.byte) {
        return false;
      }
      final ats = ai.typeSelector;
      final bts = bi.typeSelector;
      if ((ats == null) != (bts == null)) return false;
      if (ats != null && bts != null && !ats.equal(bts)) return false;
      if (ai.subclassSelectors.length != bi.subclassSelectors.length) {
        return false;
      }
      for (var j = 0; j < ai.subclassSelectors.length; j++) {
        if (!ai.subclassSelectors[j].data.equal(bi.subclassSelectors[j].data)) {
          return false;
        }
      }
    }
    return true;
  }
}

bool complexSelectorsEqual(List<ComplexSelector> a, List<ComplexSelector> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!a[i].equal(b[i])) return false;
  }
  return true;
}

int hashComplexSelectors(int hash, List<ComplexSelector> selectors) {
  for (final complex in selectors) {
    hash = hashCombine(hash, complex.selectors.length);
    for (final sel in complex.selectors) {
      final ts = sel.typeSelector;
      hash = ts != null
          ? hashCombineString(hash, ts.name.text)
          : hashCombine(hash, 0);
      hash = hashCombine(hash, sel.subclassSelectors.length);
      for (final ss in sel.subclassSelectors) {
        hash = hashCombine(hash, ss.data.hash());
      }
      hash = hashCombine(hash, sel.combinator.byte);
    }
  }
  return hash;
}

final class Combinator {
  const Combinator(this.loc, this.byte);
  static const Combinator none = Combinator(0, 0);
  final int loc;

  /// Optional, may be 0 for no combinator.
  final int byte;
}

final class CompoundSelector {
  CompoundSelector({
    this.typeSelector,
    List<SubclassSelector>? subclassSelectors,
    List<int>? nestingSelectorLocs,
    this.combinator = Combinator.none,
    this.wasEmptyFromLocalOrGlobal = false,
  })  : subclassSelectors = subclassSelectors ?? [],
        nestingSelectorLocs = nestingSelectorLocs ?? [];

  NamespacedName? typeSelector;
  List<SubclassSelector> subclassSelectors;

  /// "&" vs. "&&" is different specificity.
  List<int> nestingSelectorLocs;
  Combinator combinator;

  /// True when this is a "&" generated by a bare ":local" or ":global".
  bool wasEmptyFromLocalOrGlobal;

  bool isSingleAmpersand() =>
      nestingSelectorLocs.length == 1 &&
      combinator.byte == 0 &&
      typeSelector == null &&
      subclassSelectors.isEmpty;

  bool isInvalidBecauseEmpty() =>
      nestingSelectorLocs.isEmpty &&
      typeSelector == null &&
      subclassSelectors.isEmpty;

  /// The source range `[start, end)` of this compound selector.
  (int, int) range() {
    var start = 0;
    var end = 0;
    var empty = true;
    void expand(int s, int e) {
      if (empty) {
        start = s;
        end = e;
        empty = false;
      } else {
        if (s < start) start = s;
        if (e > end) end = e;
      }
    }

    if (combinator.byte != 0) expand(combinator.loc, combinator.loc + 1);
    final ts = typeSelector;
    if (ts != null) {
      final (s, e) = ts.range();
      expand(s, e);
    }
    for (final loc in nestingSelectorLocs) {
      expand(loc, loc + 1);
    }
    for (final ss in subclassSelectors) {
      expand(ss.start, ss.end);
    }
    return (start, end);
  }

  CompoundSelector clone() => CompoundSelector(
        typeSelector: typeSelector?.clone(),
        subclassSelectors: [
          for (final ss in subclassSelectors)
            SubclassSelector(ss.data.clone(), ss.start, ss.end)
        ],
        nestingSelectorLocs: List.of(nestingSelectorLocs),
        combinator: combinator,
        wasEmptyFromLocalOrGlobal: wasEmptyFromLocalOrGlobal,
      );
}

final class NameToken {
  const NameToken(this.text, this.start, this.end, this.kind);
  final String text;
  final int start;
  final int end;
  final int kind;

  bool equal(NameToken b) => text == b.text && kind == b.kind;
}

final class NamespacedName {
  NamespacedName(this.namespacePrefix, this.name);

  /// If present, an identifier or "*" followed by a "|" character.
  NameToken? namespacePrefix;

  /// An identifier or "*".
  NameToken name;

  (int, int) range() {
    final prefix = namespacePrefix;
    if (prefix != null) return (prefix.start, name.end);
    return (name.start, name.end);
  }

  NamespacedName clone() => NamespacedName(namespacePrefix, name);

  bool equal(NamespacedName b) {
    final ap = namespacePrefix;
    final bp = b.namespacePrefix;
    // esbuild compares the prefix against `b.Name` (sic); kept for parity.
    return name.equal(b.name) &&
        (ap == null) == (bp == null) &&
        (ap == null || bp == null || ap.equal(b.name));
  }
}

final class SubclassSelector {
  SubclassSelector(this.data, this.start, this.end);
  SS data;
  final int start;
  final int end;
}

sealed class SS {
  bool equal(SS ss);
  int hash();
  SS clone();
}

final class SSHash extends SS {
  SSHash(this.name);
  LocRef name;

  @override
  bool equal(SS ss) => ss is SSHash && name.ref == ss.name.ref;

  @override
  int hash() => 1;

  @override
  SS clone() => SSHash(name);
}

final class SSClass extends SS {
  SSClass(this.name);
  LocRef name;

  @override
  bool equal(SS ss) => ss is SSClass && name.ref == ss.name.ref;

  @override
  int hash() => 2;

  @override
  SS clone() => SSClass(name);
}

final class SSAttribute extends SS {
  SSAttribute(this.namespacedName, this.matcherOp, this.matcherValue,
      this.matcherModifier);

  /// Either "" or one of: "=" "~=" "|=" "^=" "$=" "*=".
  String matcherOp;
  String matcherValue;
  NamespacedName namespacedName;

  /// Either 0 or one of: 'i' 'I' 's' 'S'.
  int matcherModifier;

  @override
  bool equal(SS ss) =>
      ss is SSAttribute &&
      namespacedName.equal(ss.namespacedName) &&
      matcherOp == ss.matcherOp &&
      matcherValue == ss.matcherValue &&
      matcherModifier == ss.matcherModifier;

  @override
  int hash() {
    var hash = 3;
    hash = hashCombineString(hash, namespacedName.name.text);
    hash = hashCombineString(hash, matcherOp);
    return hashCombineString(hash, matcherValue);
  }

  @override
  SS clone() => SSAttribute(
      namespacedName.clone(), matcherOp, matcherValue, matcherModifier);
}

final class SSPseudoClass extends SS {
  SSPseudoClass(this.name, this.args, this.isElement);
  String name;

  /// Null when there are no parentheses.
  List<Token>? args;

  /// True when prefixed by "::" instead of ":".
  bool isElement;

  @override
  bool equal(SS ss) =>
      ss is SSPseudoClass &&
      name == ss.name &&
      tokensEqual(args ?? const [], ss.args ?? const []) &&
      isElement == ss.isElement;

  @override
  int hash() {
    var hash = 4;
    hash = hashCombineString(hash, name);
    return hashTokens(hash, args ?? const []);
  }

  // esbuild's Clone assigns the cloned args to the original (sic), so the
  // clone shares the token list; tokens are immutable here, which makes the
  // sharing harmless.
  @override
  SS clone() => SSPseudoClass(name, args, isElement);
}

/// Pseudo-classes with selector lists (esbuild `PseudoClassKind`).
abstract final class PseudoClassKind {
  static const int global = 0;
  static const int has = 1;
  static const int is_ = 2;
  static const int local = 3;
  static const int not = 4;
  static const int nthChild = 5;
  static const int nthLastChild = 6;
  static const int nthLastOfType = 7;
  static const int nthOfType = 8;
  static const int where = 9;

  static bool hasNthIndex(int kind) => kind >= nthChild && kind <= nthOfType;

  static String string(int kind) => switch (kind) {
        global => 'global',
        has => 'has',
        is_ => 'is',
        local => 'local',
        not => 'not',
        nthChild => 'nth-child',
        nthLastChild => 'nth-last-child',
        nthLastOfType => 'nth-last-of-type',
        nthOfType => 'nth-of-type',
        where => 'where',
        _ => throw StateError('Internal error'),
      };
}

/// The "An+B" syntax.
final class NthIndex {
  NthIndex(this.a, this.b);
  String a;

  /// May be "even" or "odd".
  String b;

  void minify() {
    // "even" => "2n"
    if (b == 'even') {
      a = '2';
      b = '';
      return;
    }
    // "2n+1" => "odd"
    if (a == '2' && b == '1') {
      a = '';
      b = 'odd';
      return;
    }
    // "0n+1" => "1"
    if (a == '0') {
      a = '';
      // "0n" => "0"
      if (b == '') b = '0';
      return;
    }
    // "1n+0" => "1n"
    if (b == '0' && a != '') b = '';
  }
}

final class SSPseudoClassWithSelectorList extends SS {
  SSPseudoClassWithSelectorList(this.kind, this.selectors, this.index);
  List<ComplexSelector> selectors;
  NthIndex index;
  int kind;

  @override
  bool equal(SS ss) =>
      ss is SSPseudoClassWithSelectorList &&
      kind == ss.kind &&
      index.a == ss.index.a &&
      index.b == ss.index.b &&
      complexSelectorsEqual(selectors, ss.selectors);

  @override
  int hash() {
    var hash = 5;
    hash = hashCombine(hash, kind);
    hash = hashCombineString(hash, index.a);
    hash = hashCombineString(hash, index.b);
    return hashComplexSelectors(hash, selectors);
  }

  @override
  SS clone() => SSPseudoClassWithSelectorList(
      kind, [for (final s in selectors) s.clone()], NthIndex(index.a, index.b));
}
