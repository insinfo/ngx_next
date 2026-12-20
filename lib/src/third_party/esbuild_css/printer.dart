// Ported from esbuild v0.28.2 `internal/css_printer/css_printer.go`.
// Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.
//
// Differences from esbuild: no `lineLimit` (Angular never sets it), no
// metafile, no local-name renaming (no CSS modules), and the `InlineStyle`
// feature is always supported (so "</style" is always escaped). Output is a
// Dart string; with `asciiOnly` (esbuild's default charset) it is ASCII.

import 'ast.dart';
import 'lexer.dart';
import 'source_map.dart';

/// esbuild `config.LegalComments`.
enum LegalComments { none, inline, endOfFile }

final class PrinterOptions {
  const PrinterOptions({
    this.minifyWhitespace = false,
    this.asciiOnly = true,
    this.legalComments = LegalComments.inline,
  });

  final bool minifyWhitespace;
  final bool asciiOnly;
  final LegalComments legalComments;
}

const int _quoteForURL = 0;

// Escape kinds.
const int _escapeNone = 0;
const int _escapeBackslash = 1;
const int _escapeHex = 2;

// Ident modes.
const int _identNormal = 0;
const int _identHash = 1;
const int _identDimensionUnit = 2;
const int _identDimensionUnitAfterExponent = 3;

// Trailing whitespace.
const int _mayNeedWhitespaceAfter = 0;
const int _canDiscardWhitespaceAfter = 1;

// Media query flags.
const int _mqNeedsParens = 1;
const int _mqAfterIdentifier = 2;

// Selector layouts.
const int _layoutMultiLine = 0;
const int _layoutSingleLine = 1;

/// Prints rules (esbuild `css_printer.Print`). One instance may print
/// several rule lists in sequence (the linker's prefix rules and the file),
/// sharing one output and one source map [builder].
/// The `url()` token of [url], quoted.
String cssUrl(String url) {
  final printer = CssPrinter(const PrinterOptions(asciiOnly: false))
    .._print('url(')
    .._printQuotedWithQuote(url, bestQuoteCharForString(url, false))
    .._print(')');
  return printer.css;
}

final class CssPrinter {
  CssPrinter(this.options);

  final PrinterOptions options;
  final StringBuffer _css = StringBuffer();
  Set<String>? _hasLegalComment;
  final List<String> extractedLegalComments = [];

  /// Set to record source mappings for the rules printed next.
  ChunkBuilder? builder;
  late List<ImportRecord> _importRecords;
  late List<CssSymbol> _symbols;

  String get css => _css.toString();

  bool get _minify => options.minifyWhitespace;

  void printAst(List<Rule> rules, List<ImportRecord> importRecords,
      List<CssSymbol> symbols) {
    _importRecords = importRecords;
    _symbols = symbols;
    for (final rule in rules) {
      _printRule(rule, 0, false);
    }
  }

  void write(String text) => _print(text);

  void _print(String text) {
    _css.write(text);
    builder?.output(text);
  }

  void _printCharCode(int c) {
    final text = String.fromCharCode(c);
    _css.write(text);
    builder?.output(text);
  }

  void _addMapping(int loc, [String name = '']) {
    if (!_inConditions) builder?.addSourceMapping(loc, name);
  }

  /// Whether the conditions of an `@import` are being printed (see
  /// [importConditionsLoc]).
  bool _inConditions = false;

  void _printRule(Rule rule, int indent, bool omitTrailingSemicolon) {
    final data = rule.data;
    if (data is RComment) {
      switch (options.legalComments) {
        case LegalComments.none:
          return;
        case LegalComments.endOfFile:
          // Don't record the same legal comment more than once per file.
          final seen = _hasLegalComment ??= {};
          if (!seen.add(data.text)) return;
          extractedLegalComments.add(data.text);
          return;
        case LegalComments.inline:
          break;
      }
    }

    if (builder != null) {
      var shouldPrintMapping = true;
      if (indent == 0 || _minify) {
        switch (data) {
          case RSelector() || RQualified() || RBadDeclaration():
            // These rules begin with a potentially more accurate mapping.
            shouldPrintMapping = false;
          default:
        }
      }
      if (shouldPrintMapping) _addMapping(rule.loc < 0 ? 0 : rule.loc);
      if (rule.loc == importConditionsLoc) _inConditions = true;
    }

    if (!_minify) _printIndent(indent);

    switch (data) {
      case RAtCharset():
        // It's not valid to remove the space in between these two tokens.
        _print('@charset ');
        // It's not valid to print the string with single quotes.
        _printQuotedWithQuote(data.encoding, 0x22);
        _print(';');

      case RAtImport():
        _print(_minify ? '@import' : '@import ');
        final record = _importRecords[data.importRecordIndex];
        _printQuoted(record.path);
        final conditions = data.importConditions;
        if (conditions != null) {
          var space = !_minify;
          if (conditions.layers.isNotEmpty) {
            if (space) _print(' ');
            _printTokens(conditions.layers, 0, false, 0);
            space = true;
          }
          if (conditions.supports.isNotEmpty) {
            if (space) _print(' ');
            _printTokens(conditions.supports, 0, false, 0);
            space = true;
          }
          if (conditions.queries.isNotEmpty) {
            if (space) _print(' ');
            for (var i = 0; i < conditions.queries.length; i++) {
              if (i > 0) _print(_minify ? ',' : ', ');
              _printMediaQuery(conditions.queries[i], 0);
            }
          }
        }
        _print(';');

      case RAtKeyframes():
        _print('@');
        _printIdent(data.atToken, _identNormal, _mayNeedWhitespaceAfter);
        _print(' ');
        _printSymbol(data.name.loc, data.name.ref, _identNormal,
            _canDiscardWhitespaceAfter);
        if (!_minify) _print(' ');
        _print(_minify ? '{' : '{\n');
        indent++;
        for (final block in data.blocks) {
          _addMapping(block.loc);
          if (!_minify) _printIndent(indent);
          for (var i = 0; i < block.selectors.length; i++) {
            if (i > 0) _print(_minify ? ',' : ', ');
            _print(block.selectors[i]);
          }
          if (!_minify) _print(' ');
          _printRuleBlock(block.rules, indent, block.closeBraceLoc);
          if (!_minify) _print('\n');
        }
        indent--;
        if (data.closeBraceLoc != 0) _addMapping(data.closeBraceLoc);
        if (!_minify) _printIndent(indent);
        _print('}');

      case RKnownAt():
        _print('@');
        final whitespace = data.prelude.isEmpty
            ? _canDiscardWhitespaceAfter
            : _mayNeedWhitespaceAfter;
        _printIdent(data.atToken, _identNormal, whitespace);
        if ((!_minify && data.rules != null) || data.prelude.isNotEmpty) {
          _print(' ');
        }
        _printTokens(data.prelude, 0, false, 0);
        final rules = data.rules;
        if (rules == null) {
          _print(';');
          _inConditions = false;
        } else {
          if (!_minify && data.prelude.isNotEmpty) _print(' ');
          _printRuleBlock(rules, indent, data.closeBraceLoc);
        }

      case RUnknownAt():
        _print('@');
        final whitespace = data.prelude.isEmpty
            ? _canDiscardWhitespaceAfter
            : _mayNeedWhitespaceAfter;
        _printIdent(data.atToken, _identNormal, whitespace);
        final block = data.block ?? const <Token>[];
        if ((!_minify && block.isNotEmpty) || data.prelude.isNotEmpty) {
          _print(' ');
        }
        _printTokens(data.prelude, 0, false, 0);
        if (!_minify && block.isNotEmpty && data.prelude.isNotEmpty) {
          _print(' ');
        }
        if (block.isEmpty) {
          _print(';');
        } else {
          _printTokens(block, 0, false, 0);
        }

      case RSelector():
        _printComplexSelectors(data.selectors, indent, _layoutMultiLine);
        if (!_minify) _print(' ');
        _printRuleBlock(data.rules, indent, data.closeBraceLoc);

      case RQualified():
        final hasWhitespaceAfter = _printTokens(data.prelude, 0, false, 0);
        if (!hasWhitespaceAfter && !_minify) _print(' ');
        _printRuleBlock(data.rules, indent, data.closeBraceLoc);

      case RDeclaration():
        _printIdent(data.keyText, _identNormal, _canDiscardWhitespaceAfter);
        _print(':');
        final hasWhitespaceAfter = _printTokens(data.value, indent, true, 0);
        if (data.important) {
          if (!hasWhitespaceAfter && !_minify && data.value.isNotEmpty) {
            _print(' ');
          }
          _print('!important');
        }
        if (!omitTrailingSemicolon) _print(';');

      case RBadDeclaration():
        _printTokens(data.tokens, 0, false, 0);
        if (!omitTrailingSemicolon) _print(';');

      case RComment():
        _printIndentedComment(indent, data.text);

      case RAtLayer():
        _print('@layer');
        for (var i = 0; i < data.names.length; i++) {
          if (i == 0) {
            _print(' ');
          } else if (!_minify) {
            _print(', ');
          } else {
            _print(',');
          }
          _print(data.names[i].join('.'));
        }
        final rules = data.rules;
        if (rules == null) {
          _print(';');
        } else {
          if (!_minify) _print(' ');
          _printRuleBlock(rules, indent, data.closeBraceLoc);
        }

      case RAtMedia():
        _print('@media');
        var flags = 0;
        if (_minify) {
          flags = _mqAfterIdentifier;
        } else {
          _print(' ');
        }
        for (var i = 0; i < data.queries.length; i++) {
          if (i > 0) _print(_minify ? ',' : ', ');
          _printMediaQuery(data.queries[i], flags);
          flags = 0;
        }
        if (!_minify && data.queries.isNotEmpty) _print(' ');
        _printRuleBlock(data.rules, indent, data.closeBraceLoc);

      case RAtScope():
        _print('@scope');
        final start = data.start;
        if (start != null && start.isNotEmpty) {
          _print(_minify ? '(' : ' (');
          _printComplexSelectors(start, indent, _layoutSingleLine);
          _print(')');
        }
        final end = data.end;
        if (end != null && end.isNotEmpty) {
          _print(_minify ? 'to (' : ' to (');
          _printComplexSelectors(end, indent, _layoutSingleLine);
          _print(')');
        }
        if (!_minify) _print(' ');
        _printRuleBlock(data.rules, indent, data.closeBraceLoc);
    }

    if (!_minify) _print('\n');
  }

  void _printMediaQuery(MediaQuery query, int flags) {
    final q = query.data;
    switch (q) {
      case MQArbitraryTokens():
        if ((flags & _mqAfterIdentifier) != 0) _print(' ');
        _printTokens(q.tokens, 0, false, 0);

      case MQType():
        if ((flags & _mqAfterIdentifier) != 0) _print(' ');
        _addMapping(query.loc);
        switch (q.op) {
          case mqTypeOpNot:
            _print('not ');
          case mqTypeOpOnly:
            _print('only ');
        }
        _printIdent(q.type, _identNormal, 0);
        final andOrNull = q.andOrNull;
        if (andOrNull != null) {
          _print(' and ');
          var flags = 0;
          final binary = andOrNull.data;
          if (binary is MQBinary && binary.op == mqBinaryOpOr) {
            flags = _mqNeedsParens;
          }
          _printMediaQuery(andOrNull, flags);
        }

      case MQNot():
        if ((flags & _mqNeedsParens) != 0) {
          _print('(');
        } else if ((flags & _mqAfterIdentifier) != 0) {
          _print(' ');
        }
        _addMapping(query.loc);
        _print('not ');
        _printMediaQuery(q.inner, _mqNeedsParens);
        if ((flags & _mqNeedsParens) != 0) _print(')');

      case MQBinary():
        if ((flags & _mqNeedsParens) != 0) _print('(');
        for (var i = 0; i < q.terms.length; i++) {
          if (i > 0) {
            if (!_minify) _print(' ');
            switch (q.op) {
              case mqBinaryOpAnd:
                _print('and ');
              case mqBinaryOpOr:
                _print('or ');
            }
          }
          _printMediaQuery(q.terms[i], _mqNeedsParens);
        }
        if ((flags & _mqNeedsParens) != 0) _print(')');

      case MQPlainOrBoolean():
        _print('(');
        _addMapping(query.loc);
        _printIdent(q.name, _identNormal, 0);
        final value = q.valueOrNull;
        if (value != null) {
          _print(_minify ? ':' : ': ');
          _printTokens(value, 0, false, 0);
        }
        _print(')');

      case MQRange():
        final space = _minify ? '' : ' ';
        _print('(');
        if (q.beforeCmp != MQCmp.none) {
          _printTokens(q.before, 0, false, 0);
          _print(space);
          _print(MQCmp.string(q.beforeCmp));
          _print(space);
        }
        _addMapping(q.nameLoc);
        _printIdent(q.name, _identNormal, 0);
        if (q.afterCmp != MQCmp.none) {
          _print(space);
          _print(MQCmp.string(q.afterCmp));
          _print(space);
          _printTokens(q.after, 0, false, 0);
        }
        _print(')');
    }
  }

  void _printIndentedComment(int indent, String text) {
    // Avoid generating a comment containing the character sequence "</style".
    text = escapeClosingTag(text, '/style');

    // Re-indent multi-line comments.
    while (true) {
      final newline = text.indexOf('\n');
      if (newline == -1) break;
      _print(text.substring(0, newline + 1));
      if (!_minify) _printIndent(indent);
      text = text.substring(newline + 1);
    }
    _print(text);
  }

  void _printRuleBlock(List<Rule> rules, int indent, int closeBraceLoc) {
    _inConditions = false;
    _print(_minify ? '{' : '{\n');

    for (var i = 0; i < rules.length; i++) {
      final omitTrailingSemicolon = _minify && i + 1 == rules.length;
      _printRule(rules[i], indent + 1, omitTrailingSemicolon);
    }

    if (closeBraceLoc != 0) _addMapping(closeBraceLoc);
    if (!_minify) _printIndent(indent);
    _print('}');
  }

  void _printComplexSelectors(
      List<ComplexSelector> selectors, int indent, int layout) {
    for (var i = 0; i < selectors.length; i++) {
      if (i > 0) {
        if (_minify) {
          _print(',');
        } else if (layout == _layoutMultiLine) {
          _print(',\n');
          _printIndent(indent);
        } else {
          _print(', ');
        }
      }
      final complex = selectors[i];
      for (var j = 0; j < complex.selectors.length; j++) {
        _printCompoundSelector(complex.selectors[j], j == 0, indent);
      }
    }
  }

  void _printCompoundSelector(CompoundSelector sel, bool isFirst, int indent) {
    if (!isFirst && sel.combinator.byte == 0) {
      // A space is required in between compound selectors if there is no
      // combinator in the middle.
      _print(' ');
    }

    if (sel.combinator.byte != 0) {
      if (!isFirst && !_minify) _print(' ');
      _addMapping(sel.combinator.loc);
      _printCharCode(sel.combinator.byte);
      if (!_minify) _print(' ');
    }

    final typeSelector = sel.typeSelector;
    if (typeSelector != null) {
      // There is no chance of whitespace before a subclass selector or pseudo
      // class selector.
      final whitespace = sel.subclassSelectors.isNotEmpty
          ? _canDiscardWhitespaceAfter
          : _mayNeedWhitespaceAfter;
      _printNamespacedName(typeSelector, whitespace);
    }

    for (final loc in sel.nestingSelectorLocs) {
      _addMapping(loc);
      _print('&');
    }

    for (var i = 0; i < sel.subclassSelectors.length; i++) {
      final ss = sel.subclassSelectors[i];

      // There is no chance of whitespace between subclass selectors.
      final whitespace = i + 1 < sel.subclassSelectors.length
          ? _canDiscardWhitespaceAfter
          : _mayNeedWhitespaceAfter;

      _addMapping(ss.start);

      final s = ss.data;
      switch (s) {
        case SSHash():
          _print('#');
          // This deliberately does not use identHash: "In <id-selector>, the
          // <hash-token>'s value must be an identifier."
          _printSymbol(s.name.loc, s.name.ref, _identNormal, whitespace);

        case SSClass():
          _print('.');
          _printSymbol(s.name.loc, s.name.ref, _identNormal, whitespace);

        case SSAttribute():
          _print('[');
          _printNamespacedName(s.namespacedName, _canDiscardWhitespaceAfter);
          if (s.matcherOp != '') {
            _print(s.matcherOp);
            var printAsIdent = false;

            // Print the value as an identifier if it's possible.
            if (wouldStartIdentifierWithoutEscapes(s.matcherValue)) {
              printAsIdent = true;
              for (final c in s.matcherValue.runes) {
                if (!isNameContinue(c)) {
                  printAsIdent = false;
                  break;
                }
              }
            }

            if (printAsIdent) {
              _printIdent(
                  s.matcherValue, _identNormal, _canDiscardWhitespaceAfter);
            } else {
              _printQuoted(s.matcherValue);
            }
          }
          if (s.matcherModifier != 0) {
            _print(' ');
            _printCharCode(s.matcherModifier);
          }
          _print(']');

        case SSPseudoClass():
          _printPseudoClassSelector(s, whitespace);

        case SSPseudoClassWithSelectorList():
          _print(':');
          _print(PseudoClassKind.string(s.kind));
          _print('(');
          if (s.index.a != '' || s.index.b != '') {
            _printNthIndex(s.index);
            if (s.selectors.isNotEmpty) {
              if (_minify && s.selectors[0].selectors[0].typeSelector == null) {
                _print(' of');
              } else {
                _print(' of ');
              }
            }
          }
          _printComplexSelectors(s.selectors, indent, _layoutSingleLine);
          _print(')');
      }
    }
  }

  void _printNthIndex(NthIndex index) {
    if (index.a != '') {
      if (index.a == '-1') {
        _print('-');
      } else if (index.a != '1') {
        _print(index.a);
      }
      _print('n');
      if (index.b != '') {
        if (!index.b.startsWith('-')) _print('+');
        _print(index.b);
      }
    } else if (index.b != '') {
      _print(index.b);
    }
  }

  void _printNamespacedName(NamespacedName nsName, int whitespace) {
    final prefix = nsName.namespacePrefix;
    if (prefix != null) {
      _addMapping(prefix.start);
      switch (prefix.kind) {
        case T.ident:
          _printIdent(prefix.text, _identNormal, _canDiscardWhitespaceAfter);
        case T.delimAsterisk:
          _print('*');
        default:
          throw StateError('Internal error');
      }
      _print('|');
    }

    _addMapping(nsName.name.start);

    switch (nsName.name.kind) {
      case T.ident:
        _printIdent(nsName.name.text, _identNormal, whitespace);
      case T.delimAsterisk:
        _print('*');
      case T.delimAmpersand:
        _print('&');
      default:
        throw StateError('Internal error');
    }
  }

  void _printPseudoClassSelector(SSPseudoClass pseudo, int whitespace) {
    _print(pseudo.isElement ? '::' : ':');

    // This checks for null so we can distinguish ":is()" from ":is".
    final args = pseudo.args;
    if (args != null) {
      _printIdent(pseudo.name, _identNormal, _canDiscardWhitespaceAfter);
      _print('(');
      _printTokens(args, 0, false, 0);
      _print(')');
    } else {
      _printIdent(pseudo.name, _identNormal, whitespace);
    }
  }

  void _printQuoted(String text) =>
      _printQuotedWithQuote(text, bestQuoteCharForString(text, false));

  void _printWithEscape(
      int c, int escape, String text, int i, bool mayNeedWhitespaceAfter) {
    if (escape == _escapeBackslash &&
        ((c >= 0x30 && c <= 0x39) ||
            (c >= 0x61 && c <= 0x66) ||
            (c >= 0x41 && c <= 0x46))) {
      // Hexadecimal characters cannot use a plain backslash escape.
      escape = _escapeHex;
    }

    switch (escape) {
      case _escapeNone:
        _printCharCode(c);

      case _escapeBackslash:
        _print('\\');
        _printCharCode(c);

      case _escapeHex:
        final hex = '\\${c.toRadixString(16)}';
        _print(hex);

        // Make sure the next character is not interpreted as part of the
        // escape sequence.
        if (hex.length < 1 + 6) {
          final next = i + (c > 0xFFFF ? 2 : 1);
          if (next < text.length) {
            final n = text.codeUnitAt(next);
            if (n == 0x20 ||
                n == 0x09 ||
                (n >= 0x30 && n <= 0x39) ||
                (n >= 0x61 && n <= 0x66) ||
                (n >= 0x41 && n <= 0x46)) {
              _print(' ');
            }
          } else if (mayNeedWhitespaceAfter) {
            // If the last character is a hexadecimal escape, print a space
            // afterwards for the escape sequence to consume.
            _print(' ');
          }
        }
    }
  }

  void _printQuotedWithQuote(String text, int quote) {
    if (quote != _quoteForURL) _printCharCode(quote);

    final n = text.length;
    var i = 0;
    var runStart = 0;

    while (i < n) {
      var c = text.codeUnitAt(i);
      var width = 1;
      if ((c & 0xFC00) == 0xD800 &&
          i + 1 < n &&
          (text.codeUnitAt(i + 1) & 0xFC00) == 0xDC00) {
        c = 0x10000 + ((c - 0xD800) << 10) + (text.codeUnitAt(i + 1) - 0xDC00);
        width = 2;
      }
      var escape = _escapeNone;

      switch (c) {
        case 0x00 || 0x0D || 0x0A || 0x0C:
          // Use a hexadecimal escape for characters that would be invalid
          // escapes.
          escape = _escapeHex;

        case 0x5C:
          escape = _escapeBackslash;

        case 0x28 || 0x29 || 0x20 || 0x09 || 0x22 || 0x27:
          if (c == quote) {
            escape = _escapeBackslash;
          } else if (quote == _quoteForURL) {
            // These characters must be escaped in URL tokens.
            escape = _escapeBackslash;
          }

        case 0x2F: // '/'
          // Avoid generating the sequence "</style" in CSS code.
          if (i >= 1 &&
              text.codeUnitAt(i - 1) == 0x3C &&
              i + 6 <= n &&
              equalFold(text.substring(i + 1, i + 6), 'style')) {
            escape = _escapeBackslash;
          }

        default:
          if (c == quote) {
            escape = _escapeBackslash;
          } else if ((options.asciiOnly && c >= 0x80) || c == 0xFEFF) {
            escape = _escapeHex;
          }
      }

      if (escape != _escapeNone) {
        if (runStart < i) _print(text.substring(runStart, i));
        _printWithEscape(c, escape, text, i, false);
        runStart = i + width;
      }
      i += width;
    }

    if (runStart < n) _print(text.substring(runStart));

    if (quote != _quoteForURL) _printCharCode(quote);
  }

  void _printIdent(String text, int mode, int whitespace) {
    final n = text.length;

    // Special escape behavior for the first character.
    var initialEscape = _escapeNone;
    switch (mode) {
      case _identNormal:
        if (!wouldStartIdentifierWithoutEscapes(text)) {
          initialEscape = _escapeBackslash;
        }
      case _identDimensionUnit || _identDimensionUnitAfterExponent:
        if (!wouldStartIdentifierWithoutEscapes(text)) {
          initialEscape = _escapeBackslash;
        } else if (n > 0) {
          final c = text.codeUnitAt(0);
          if (c >= 0x30 && c <= 0x39) {
            // Unit: "2x"
            initialEscape = _escapeHex;
          } else if ((c == 0x65 || c == 0x45) &&
              mode != _identDimensionUnitAfterExponent) {
            if (n >= 2 && _isDigit(text.codeUnitAt(1))) {
              // Unit: "e2x"
              initialEscape = _escapeHex;
            } else if (n >= 3 &&
                text.codeUnitAt(1) == 0x2D &&
                _isDigit(text.codeUnitAt(2))) {
              // Unit: "e-2x"
              initialEscape = _escapeHex;
            }
          }
        }
    }

    // Fast path: the identifier does not need to be escaped.
    if (initialEscape == _escapeNone) {
      var needsEscape = false;
      for (var i = 0; i < n; i++) {
        final c = text.codeUnitAt(i);
        if (c >= 0x80 || !isNameContinue(c)) {
          needsEscape = true;
          break;
        }
      }
      if (!needsEscape) {
        _print(text);
        return;
      }
    }

    // Slow path: the identifier needs to be escaped.
    var i = 0;
    while (i < n) {
      var c = text.codeUnitAt(i);
      var width = 1;
      if ((c & 0xFC00) == 0xD800 &&
          i + 1 < n &&
          (text.codeUnitAt(i + 1) & 0xFC00) == 0xDC00) {
        c = 0x10000 + ((c - 0xD800) << 10) + (text.codeUnitAt(i + 1) - 0xDC00);
        width = 2;
      }
      var escape = _escapeNone;

      if (options.asciiOnly && c >= 0x80) {
        escape = _escapeHex;
      } else if (c == 0x0D || c == 0x0A || c == 0x0C || c == 0xFEFF) {
        // Use a hexadecimal escape for characters that would be invalid
        // escapes.
        escape = _escapeHex;
      } else {
        // Escape non-identifier characters.
        if (!isNameContinue(c)) escape = _escapeBackslash;

        // Special escape behavior for the first character.
        if (i == 0 && initialEscape != _escapeNone) escape = initialEscape;
      }

      // If the last character is a hexadecimal escape, print a space
      // afterwards for the escape sequence to consume.
      final mayNeedWhitespaceAfter = whitespace == _mayNeedWhitespaceAfter &&
          escape != _escapeNone &&
          i + width == n;
      _printWithEscape(c, escape, text, i, mayNeedWhitespaceAfter);
      i += width;
    }
  }

  void _printSymbol(int loc, int ref, int mode, int whitespace) {
    final name = _symbols[ref].originalName;
    // No renaming: the original name is the printed name, so no name entry.
    _addMapping(loc);
    _printIdent(name, mode, whitespace);
  }

  void _printIndent(int indent) {
    for (var i = 0; i < indent; i++) {
      _print('  ');
    }
  }

  /// Returns whether the printed tokens end with whitespace.
  bool _printTokens(List<Token> tokens, int indent, bool isDeclaration,
      int multiLineCommaPeriod) {
    var hasWhitespaceAfter =
        tokens.isNotEmpty && (tokens[0].whitespace & whitespaceBefore) != 0;

    // Pretty-print long comma-separated declarations of 3 or more items.
    var commaPeriod = multiLineCommaPeriod;
    if (!_minify && isDeclaration) {
      var commaCount = 0;
      for (final t in tokens) {
        if (t.kind == T.comma) {
          commaCount++;
          if (commaCount >= 2) {
            commaPeriod = 1;
            break;
          }
        }
        if (t.kind == T.function && _functionMultiLineCommaPeriod(t) > 0) {
          commaPeriod = 1;
          break;
        }
      }
    }

    var commaCount = 0;
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t.kind == T.comma) commaCount++;
      if (t.kind == T.whitespace) {
        hasWhitespaceAfter = true;
        continue;
      }
      if (hasWhitespaceAfter) {
        if (commaPeriod > 0 &&
            (i == 0 ||
                (tokens[i - 1].kind == T.comma &&
                    commaCount % commaPeriod == 0))) {
          _print('\n');
          _printIndent(indent + 1);
        } else {
          _print(' ');
        }
      }
      hasWhitespaceAfter = (t.whitespace & whitespaceAfter) != 0 ||
          (i + 1 < tokens.length &&
              (tokens[i + 1].whitespace & whitespaceBefore) != 0);

      final whitespace = hasWhitespaceAfter
          ? _mayNeedWhitespaceAfter
          : _canDiscardWhitespaceAfter;

      _addMapping(t.loc);

      switch (t.kind) {
        case T.ident:
          _printIdent(t.text, _identNormal, whitespace);

        case T.symbol:
          _printSymbol(t.loc, t.payloadIndex, _identNormal, whitespace);

        case T.function:
          _printIdent(t.text, _identNormal, whitespace);
          _print('(');

        case T.dimension:
          final value = t.dimensionValue;
          _print(value);
          final mode = value.contains('e') || value.contains('E')
              ? _identDimensionUnitAfterExponent
              : _identDimensionUnit;
          _printIdent(t.dimensionUnit, mode, whitespace);

        case T.atKeyword:
          _print('@');
          _printIdent(t.text, _identNormal, whitespace);

        case T.hash:
          _print('#');
          _printIdent(t.text, _identHash, whitespace);

        case T.string:
          _printQuoted(t.text);

        case T.url:
          final record = _importRecords[t.payloadIndex];
          final text = record.path;
          _print('url(');
          _printQuotedWithQuote(
              text, bestQuoteCharForString(text, !record.isQuoted));
          _print(')');

        case T.unterminatedString:
          // We must end this with a newline so that this string stays
          // unterminated.
          _print(t.text);
          _print('\n');
          if (!_minify) _printIndent(indent);
          hasWhitespaceAfter = false;

        default:
          _print(t.text);
      }

      final children = t.children;
      if (children != null) {
        var childCommaPeriod = 0;
        if (commaPeriod > 0 && isDeclaration) {
          childCommaPeriod = _functionMultiLineCommaPeriod(t);
        }

        if (childCommaPeriod > 0) {
          indent++;
          if (!_minify) {
            _print('\n');
            _printIndent(indent + 1);
          }
        }

        _printTokens(children, indent, false, childCommaPeriod);

        if (childCommaPeriod > 0) indent--;

        switch (t.kind) {
          case T.function || T.openParen:
            _print(')');
          case T.openBrace:
            _print('}');
          case T.openBracket:
            _print(']');
        }
      }
    }
    if (hasWhitespaceAfter) _print(' ');
    return hasWhitespaceAfter;
  }
}

int _functionMultiLineCommaPeriod(Token token) {
  if (token.kind == T.function) {
    var commaCount = 0;
    for (final t in token.children!) {
      if (t.kind == T.comma) commaCount++;
    }

    switch (token.text.toLowerCase()) {
      case 'linear-gradient' ||
            'radial-gradient' ||
            'conic-gradient' ||
            'repeating-linear-gradient' ||
            'repeating-radial-gradient' ||
            'repeating-conic-gradient':
        if (commaCount >= 2) return 1;
      case 'matrix':
        if (commaCount == 5) return 2;
      case 'matrix3d':
        if (commaCount == 15) return 4;
    }
  }
  return 0;
}

int bestQuoteCharForString(String text, bool forURL) {
  var forURLCost = 0;
  var singleCost = 2;
  var doubleCost = 2;

  for (var i = 0; i < text.length; i++) {
    switch (text.codeUnitAt(i)) {
      case 0x27:
        forURLCost++;
        singleCost++;
      case 0x22:
        forURLCost++;
        doubleCost++;
      case 0x28 || 0x29 || 0x20 || 0x09:
        forURLCost++;
      case 0x5C || 0x0A || 0x0D || 0x0C:
        forURLCost++;
        singleCost++;
        doubleCost++;
    }
  }

  // Quotes can sometimes be omitted for URL tokens.
  if (forURL && forURLCost < singleCost && forURLCost < doubleCost) {
    return _quoteForURL;
  }

  // Prefer double quotes to single quotes if there is no cost difference.
  if (singleCost < doubleCost) return 0x27;
  return 0x22;
}

/// esbuild `helpers.EscapeClosingTag`.
String escapeClosingTag(String text, String slashTag) {
  if (slashTag.isEmpty) return text;
  var i = text.indexOf('</');
  if (i < 0) return text;
  final b = StringBuffer();
  while (true) {
    b.write(text.substring(0, i + 1));
    text = text.substring(i + 1);
    if (text.length >= slashTag.length &&
        equalFold(text.substring(0, slashTag.length), slashTag)) {
      b.write('\\');
    }
    i = text.indexOf('</');
    if (i < 0) break;
  }
  b.write(text);
  return b.toString();
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
