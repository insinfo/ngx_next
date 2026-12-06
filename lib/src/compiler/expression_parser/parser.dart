// Ported from angular/packages/compiler/src/expression_parser/parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * The TS parser accepts `InterpolatedAttributeToken[] | InterpolatedTextToken[]` from
//   `../ml_parser/tokens`. To avoid a dependency on the ml_parser port, this file declares the
//   minimal [ExpressionInterpolatedToken] interface instead; ml_parser tokens can implement it
//   (or be adapted to it) when the two ports are wired together.
// * JS string APIs that tolerate out-of-range indices (`substring`) are wrapped in a helper that
//   reproduces the JS semantics instead of throwing.
// ignore_for_file: constant_identifier_names

import '../chars.dart' as chars;
import '../parse_util.dart' show ParseError, ParseSourceSpan;
import 'ast.dart';
import 'lexer.dart'
    show EOF, Lexer, StringToken, StringTokenKind, Token, TokenType;

/// Minimal view of an ml_parser interpolated token (TS: `InterpolatedAttributeToken |
/// InterpolatedTextToken`), i.e. one of `TEXT` / `ATTR_VALUE_TEXT`, `INTERPOLATION` /
/// `ATTR_VALUE_INTERPOLATION` or `ENCODED_ENTITY` tokens produced by the HTML lexer for a text
/// node or attribute value containing interpolations.
///
/// The parser only needs:
/// * [parts]: the token parts. For an `ENCODED_ENTITY` token these are `[decoded, encoded]`;
///   for interpolation tokens they are `[startMarker, expression, endMarker]` (the end marker may
///   be missing); for text tokens a single part.
/// * [sourceSpan]: the token's span in the original template. The span of an interpolation token
///   (always at odd indexes in the token list) is used for accurate expression error locations.
/// * [isEncodedEntity]: whether the token is an `ENCODED_ENTITY` token (TS:
///   `token.type === TokenType.ENCODED_ENTITY`).
abstract interface class ExpressionInterpolatedToken {
  List<String> get parts;
  ParseSourceSpan get sourceSpan;
  bool get isEncodedEntity;
}

class InterpolationPiece {
  InterpolationPiece(
      {required this.text, required this.start, required this.end});

  String text;
  int start;
  int end;
}

class SplitInterpolation {
  SplitInterpolation(this.strings, this.expressions, this.offsets);

  List<InterpolationPiece> strings;
  List<InterpolationPiece> expressions;
  List<int> offsets;
}

class TemplateBindingParseResult {
  TemplateBindingParseResult(this.templateBindings, this.warnings, this.errors);

  List<TemplateBinding> templateBindings;
  List<String> warnings;
  List<ParseError> errors;
}

/// Represents the possible parse modes to be used as a bitmask.
enum ParseFlags {
  None(0),

  /// Whether an output binding is being parsed.
  Action(1 << 0);

  const ParseFlags(this.value);

  /// Bitmask value of the flag.
  final int value;
}

String _getLocation(ParseSourceSpan span) {
  final location = span.start.toString();
  return location.isNotEmpty ? location : '(unknown)';
}

class Parser {
  Parser(this._lexer, {this.namedArguments = false});

  final Lexer _lexer;

  /// Whether calls accept named arguments (`f(a, name: b)`) and a trailing
  /// comma, as Dart calls: AngularDart templates (ngcompiler's expression
  /// parser).
  final bool namedArguments;

  ASTWithSource parseAction(
    String input,
    ParseSourceSpan parseSourceSpan,
    int absoluteOffset,
  ) {
    final errors = <ParseError>[];
    _checkNoInterpolation(errors, input, parseSourceSpan);
    final sourceToLex = _stripComments(input).stripped;
    final tokens = _lexer.tokenize(sourceToLex);
    final ast = _ParseAST(
      input,
      parseSourceSpan,
      absoluteOffset,
      tokens,
      ParseFlags.Action,
      errors,
      0, namedArguments: namedArguments).parseChain();

    return ASTWithSource(
        ast, input, _getLocation(parseSourceSpan), absoluteOffset, errors);
  }

  ASTWithSource parseBinding(
    String input,
    ParseSourceSpan parseSourceSpan,
    int absoluteOffset,
  ) {
    final errors = <ParseError>[];
    final ast =
        _parseBindingAst(input, parseSourceSpan, absoluteOffset, errors);
    return ASTWithSource(
        ast, input, _getLocation(parseSourceSpan), absoluteOffset, errors);
  }

  List<String> _checkSimpleExpression(AST ast) {
    final checker = _SimpleExpressionChecker();
    ast.visit(checker);
    return checker.errors;
  }

  // Host bindings parsed here
  ASTWithSource parseSimpleBinding(
    String input,
    ParseSourceSpan parseSourceSpan,
    int absoluteOffset,
  ) {
    final errors = <ParseError>[];
    final ast =
        _parseBindingAst(input, parseSourceSpan, absoluteOffset, errors);
    final simplExpressionErrors = _checkSimpleExpression(ast);

    if (simplExpressionErrors.isNotEmpty) {
      errors.add(
        _getParseError(
          'Host binding expression cannot contain ${simplExpressionErrors.join(' ')}',
          input,
          '',
          parseSourceSpan,
        ),
      );
    }
    return ASTWithSource(
        ast, input, _getLocation(parseSourceSpan), absoluteOffset, errors);
  }

  AST _parseBindingAst(
    String input,
    ParseSourceSpan parseSourceSpan,
    int absoluteOffset,
    List<ParseError> errors,
  ) {
    _checkNoInterpolation(errors, input, parseSourceSpan);
    final sourceToLex = _stripComments(input).stripped;
    final tokens = _lexer.tokenize(sourceToLex);
    return _ParseAST(
      input,
      parseSourceSpan,
      absoluteOffset,
      tokens,
      ParseFlags.None,
      errors,
      0, namedArguments: namedArguments).parseChain();
  }

  /// Parse microsyntax template expression and return a list of bindings or
  /// parsing errors in case the given expression is invalid.
  ///
  /// For example,
  /// ```html
  ///   <div *ngFor="let item of items">
  ///         ^      ^ absoluteValueOffset for `templateValue`
  ///         absoluteKeyOffset for `templateKey`
  /// ```
  /// contains three bindings:
  /// 1. ngFor -> null
  /// 2. item -> NgForOfContext.$implicit
  /// 3. ngForOf -> items
  ///
  /// This is apparent from the de-sugared template:
  /// ```html
  ///   <ng-template ngFor let-item [ngForOf]="items">
  /// ```
  ///
  /// [templateKey] name of directive, without the * prefix. For example: ngIf, ngFor
  /// [templateValue] RHS of the microsyntax attribute
  /// [parseSourceSpan] span of the template (its location is the template url)
  /// [absoluteKeyOffset] start of the `templateKey`
  /// [absoluteValueOffset] start of the `templateValue`
  TemplateBindingParseResult parseTemplateBindings(
    String templateKey,
    String templateValue,
    ParseSourceSpan parseSourceSpan,
    int absoluteKeyOffset,
    int absoluteValueOffset,
  ) {
    final tokens = _lexer.tokenize(templateValue);
    final errors = <ParseError>[];
    final parser = _ParseAST(
      templateValue,
      parseSourceSpan,
      absoluteValueOffset,
      tokens,
      ParseFlags.None,
      errors,
      0 /* relative offset */, namedArguments: namedArguments);
    return parser.parseTemplateBindings(
      TemplateBindingIdentifier(
        source: templateKey,
        span: AbsoluteSourceSpan(
            absoluteKeyOffset, absoluteKeyOffset + templateKey.length),
      ),
    );
  }

  ASTWithSource? parseInterpolation(
    String input,
    ParseSourceSpan parseSourceSpan,
    int absoluteOffset,
    List<ExpressionInterpolatedToken>? interpolatedTokens,
  ) {
    final errors = <ParseError>[];
    final split = splitInterpolation(
      input,
      parseSourceSpan,
      errors,
      interpolatedTokens,
    );
    final strings = split.strings;
    final expressions = split.expressions;
    final offsets = split.offsets;
    if (expressions.isEmpty) return null;

    final expressionNodes = <AST>[];

    for (var i = 0; i < expressions.length; ++i) {
      // If we have a token for the specific expression, it's preferrable to use it because it
      // allows us to produce more accurate error messages. The expressions are always at the odd
      // indexes inside the tokens.
      final tokenIndex = i * 2 + 1;
      final expressionSpan =
          interpolatedTokens != null && tokenIndex < interpolatedTokens.length
              ? interpolatedTokens[tokenIndex].sourceSpan
              : null;
      final expressionText = expressions[i].text;
      final stripResult = _stripComments(expressionText);
      final sourceToLex = stripResult.stripped;
      final hasComments = stripResult.hasComments;
      final tokens = _lexer.tokenize(sourceToLex);

      if (hasComments && sourceToLex.trim().isEmpty && tokens.isEmpty) {
        // Empty expressions error are handled futher down, here we only take care of the comment case
        errors.add(
          _getParseError(
            'Interpolation expression cannot only contain a comment',
            input,
            'at column ${expressions[i].start} in',
            parseSourceSpan,
          ),
        );
        continue;
      }

      final ast = _ParseAST(
        expressionSpan != null ? expressionText : input,
        expressionSpan ?? parseSourceSpan,
        absoluteOffset,
        tokens,
        ParseFlags.None,
        errors,
        offsets[i], namedArguments: namedArguments).parseChain();
      expressionNodes.add(ast);
    }

    return _createInterpolationAst(
      strings.map((s) => s.text).toList(),
      expressionNodes,
      input,
      _getLocation(parseSourceSpan),
      absoluteOffset,
      errors,
    );
  }

  /// Similar to `parseInterpolation`, but treats the provided string as a single expression
  /// element that would normally appear within the interpolation prefix and suffix (`{{` and `}}`).
  /// This is used for parsing the switch expression in ICUs.
  ASTWithSource parseInterpolationExpression(
    String expression,
    ParseSourceSpan parseSourceSpan,
    int absoluteOffset,
  ) {
    final sourceToLex = _stripComments(expression).stripped;
    final tokens = _lexer.tokenize(sourceToLex);
    final errors = <ParseError>[];
    final ast = _ParseAST(
      expression,
      parseSourceSpan,
      absoluteOffset,
      tokens,
      ParseFlags.None,
      errors,
      0, namedArguments: namedArguments).parseChain();
    final strings = ['', '']; // The prefix and suffix strings are both empty
    return _createInterpolationAst(
      strings,
      [ast],
      expression,
      _getLocation(parseSourceSpan),
      absoluteOffset,
      errors,
    );
  }

  ASTWithSource _createInterpolationAst(
    List<String> strings,
    List<AST> expressions,
    String input,
    String location,
    int absoluteOffset,
    List<ParseError> errors,
  ) {
    final span = ParseSpan(0, input.length);
    final interpolation = Interpolation(
      span,
      span.toAbsolute(absoluteOffset),
      strings,
      expressions,
    );
    return ASTWithSource(
        interpolation, input, location, absoluteOffset, errors);
  }

  /// Splits a string of text into "raw" text segments and expressions present in interpolations in
  /// the string.
  /// Returns `null` if there are no interpolations, otherwise a
  /// `SplitInterpolation` with splits that look like
  ///   <raw text> <expression> <raw text> ... <raw text> <expression> <raw text>
  SplitInterpolation splitInterpolation(
    String input,
    ParseSourceSpan parseSourceSpan,
    List<ParseError> errors,
    List<ExpressionInterpolatedToken>? interpolatedTokens,
  ) {
    final strings = <InterpolationPiece>[];
    final expressions = <InterpolationPiece>[];
    final offsets = <int>[];
    final inputToTemplateIndexMap = interpolatedTokens != null
        ? _getIndexMapForOriginalTemplate(interpolatedTokens)
        : null;
    var i = 0;
    var atInterpolation = false;
    var extendLastString = false;
    const interpStart = '{{';
    const interpEnd = '}}';
    while (i < input.length) {
      if (!atInterpolation) {
        // parse until starting {{
        final start = i;
        i = input.indexOf(interpStart, i);
        if (i == -1) {
          i = input.length;
        }
        final text = input.substring(start, i);
        strings.add(InterpolationPiece(text: text, start: start, end: i));

        atInterpolation = true;
      } else {
        // parse from starting {{ to ending }} while ignoring content inside quotes.
        final fullStart = i;
        final exprStart = fullStart + interpStart.length;
        final exprEnd = _getInterpolationEndIndex(input, interpEnd, exprStart);
        if (exprEnd == -1) {
          // Could not find the end of the interpolation; do not parse an expression.
          // Instead we should extend the content on the last raw string.
          atInterpolation = false;
          extendLastString = true;
          break;
        }
        final fullEnd = exprEnd + interpEnd.length;

        final text = input.substring(exprStart, exprEnd);
        if (text.trim().isEmpty) {
          errors.add(
            _getParseError(
              'Blank expressions are not allowed in interpolated strings',
              input,
              'at column $i in',
              parseSourceSpan,
            ),
          );
        }
        expressions.add(
            InterpolationPiece(text: text, start: fullStart, end: fullEnd));
        final startInOriginalTemplate =
            inputToTemplateIndexMap?[fullStart] ?? fullStart;
        final offset = startInOriginalTemplate + interpStart.length;
        offsets.add(offset);

        i = fullEnd;
        atInterpolation = false;
      }
    }
    if (!atInterpolation) {
      // If we are now at a text section, add the remaining content as a raw string.
      if (extendLastString) {
        final piece = strings[strings.length - 1];
        piece.text += input.substring(i);
        piece.end = input.length;
      } else {
        strings.add(InterpolationPiece(
            text: input.substring(i), start: i, end: input.length));
      }
    }
    return SplitInterpolation(strings, expressions, offsets);
  }

  /// [sourceSpanOrLocation] is either a [ParseSourceSpan] or a location `String`.
  ASTWithSource wrapLiteralPrimitive(
    String? input,
    Object sourceSpanOrLocation,
    int absoluteOffset,
  ) {
    final span = ParseSpan(0, input == null ? 0 : input.length);
    return ASTWithSource(
      LiteralPrimitive(span, span.toAbsolute(absoluteOffset), input),
      input,
      sourceSpanOrLocation is String
          ? sourceSpanOrLocation
          : _getLocation(sourceSpanOrLocation as ParseSourceSpan),
      absoluteOffset,
      [],
    );
  }

  ({String stripped, bool hasComments}) _stripComments(String input) {
    final i = _commentStart(input);
    return i != null
        ? (stripped: input.substring(0, i), hasComments: true)
        : (stripped: input, hasComments: false);
  }

  int? _commentStart(String input) {
    int? outerQuote;
    for (var i = 0; i < input.length - 1; i++) {
      final char = input.codeUnitAt(i);
      final nextChar = input.codeUnitAt(i + 1);

      if (char == chars.$BACKSLASH) {
        i++;
        continue;
      }

      if (char == chars.$SLASH &&
          nextChar == chars.$SLASH &&
          outerQuote == null) return i;

      if (outerQuote == char) {
        outerQuote = null;
      } else if (outerQuote == null && chars.isQuote(char)) {
        outerQuote = char;
      }
    }
    return null;
  }

  void _checkNoInterpolation(
    List<ParseError> errors,
    String input,
    ParseSourceSpan parseSourceSpan,
  ) {
    var startIndex = -1;
    var endIndex = -1;

    for (final charIndex in _forEachUnquotedChar(input, 0)) {
      if (startIndex == -1) {
        if (input.startsWith('{{')) {
          startIndex = charIndex;
        }
      } else {
        endIndex = _getInterpolationEndIndex(input, '}}', charIndex);
        if (endIndex > -1) {
          break;
        }
      }
    }

    if (startIndex > -1 && endIndex > -1) {
      errors.add(
        _getParseError(
          'Got interpolation ({{}}) where expression was expected',
          input,
          'at column $startIndex in',
          parseSourceSpan,
        ),
      );
    }
  }

  /// Finds the index of the end of an interpolation expression
  /// while ignoring comments and quoted content.
  int _getInterpolationEndIndex(String input, String expressionEnd, int start) {
    for (final charIndex in _forEachUnquotedChar(input, start)) {
      if (input.startsWith(expressionEnd, charIndex)) {
        return charIndex;
      }

      // Nothing else in the expression matters after we've
      // hit a comment so look directly for the end token.
      if (input.startsWith('//', charIndex)) {
        return input.indexOf(expressionEnd, charIndex);
      }
    }

    return -1;
  }

  /// Generator used to iterate over the character indexes of a string that are outside of quotes.
  /// [input] String to loop through.
  /// [start] Index within the string at which to start.
  Iterable<int> _forEachUnquotedChar(String input, int start) sync* {
    String? currentQuote;
    var escapeCount = 0;
    for (var i = start; i < input.length; i++) {
      final char = input[i];
      // Skip the characters inside quotes. Note that we only care about the outer-most
      // quotes matching up and we need to account for escape characters.
      if (chars.isQuote(input.codeUnitAt(i)) &&
          (currentQuote == null || currentQuote == char) &&
          escapeCount % 2 == 0) {
        currentQuote = currentQuote == null ? char : null;
      } else if (currentQuote == null) {
        yield i;
      }
      escapeCount = char == r'\' ? escapeCount + 1 : 0;
    }
  }
}

/// Describes a stateful context an expression parser is in.
enum ParseContextFlags {
  None(0),

  /// A Writable context is one in which a value may be written to an lvalue.
  /// For example, after we see a property access, we may expect a write to the
  /// property via the "=" operator.
  ///   prop
  ///        ^ possible "=" after
  Writable(1);

  const ParseContextFlags(this.value);

  final int value;
}

/// Possible flags that can be used in a regex literal.
const Set<String> _SUPPORTED_REGEX_FLAGS = {
  'd',
  'g',
  'i',
  'm',
  's',
  'u',
  'v',
  'y'
};

class _ParseAST {
  _ParseAST(
    this.input,
    this.parseSourceSpan,
    this.absoluteOffset,
    this.tokens,
    this.parseFlags,
    this.errors,
    this.offset, {
    this.namedArguments = false,
  });

  /// Whether calls accept named arguments (`f(a, name: b)`, AngularDart
  /// templates).
  final bool namedArguments;

  final String input;
  final ParseSourceSpan parseSourceSpan;
  final int absoluteOffset;
  final List<Token> tokens;
  ParseFlags parseFlags;
  final List<ParseError> errors;
  final int offset;

  int rparensExpected = 0;
  int rbracketsExpected = 0;
  int rbracesExpected = 0;
  int context = ParseContextFlags.None.value;

  // Cache of expression start and input indeces to the absolute source span they map to, used to
  // prevent creating superfluous source spans in `sourceSpan`.
  // A serial of the expression start and input index is used for mapping because both are stateful
  // and may change for subsequent expressions visited by the parser.
  final Map<String, AbsoluteSourceSpan> sourceSpanCache = {};

  int index = 0;

  bool get _isAction => (parseFlags.value & ParseFlags.Action.value) != 0;

  Token peek(int offset) {
    final i = index + offset;
    return i < tokens.length ? tokens[i] : EOF;
  }

  Token get next => peek(0);

  /// Whether all the parser input has been processed.
  bool get atEOF => index >= tokens.length;

  /// Index of the next token to be processed, or the end of the last token if all have been
  /// processed.
  int get inputIndex => atEOF ? currentEndIndex : next.index + offset;

  /// End index of the last processed token, or the start of the first token if none have been
  /// processed.
  int get currentEndIndex {
    if (index > 0) {
      final curToken = peek(-1);
      return curToken.end + offset;
    }
    // No tokens have been processed yet; return the next token's start or the length of the input
    // if there is no token.
    if (tokens.isEmpty) {
      return input.length + offset;
    }
    return next.index + offset;
  }

  /// Returns the absolute offset of the start of the current token.
  int get currentAbsoluteOffset => absoluteOffset + inputIndex;

  /// Retrieve a `ParseSpan` from `start` to the current position (or to `artificialEndIndex` if
  /// provided).
  ///
  /// [start] Position from which the `ParseSpan` will start.
  /// [artificialEndIndex] Optional ending index to be used if provided (and if greater than the
  ///     natural ending index)
  ParseSpan span(int start, [int? artificialEndIndex]) {
    var endIndex = currentEndIndex;
    if (artificialEndIndex != null && artificialEndIndex > currentEndIndex) {
      endIndex = artificialEndIndex;
    }

    // In some unusual parsing scenarios (like when certain tokens are missing and an `EmptyExpr` is
    // being created), the current token may already be advanced beyond the `currentEndIndex`. This
    // appears to be a deep-seated parser bug.
    //
    // As a workaround for now, swap the start and end indices to ensure a valid `ParseSpan`.
    // TODO(alxhub): fix the bug upstream in the parser state, and remove this workaround.
    if (start > endIndex) {
      final tmp = endIndex;
      endIndex = start;
      start = tmp;
    }

    return ParseSpan(start, endIndex);
  }

  AbsoluteSourceSpan sourceSpan(int start, [int? artificialEndIndex]) {
    final serial = '$start@$inputIndex:$artificialEndIndex';
    return sourceSpanCache.putIfAbsent(
      serial,
      () => span(start, artificialEndIndex).toAbsolute(absoluteOffset),
    );
  }

  void advance() {
    index++;
  }

  /// Executes a callback in the provided context.
  T withContext<T>(ParseContextFlags context, T Function() cb) {
    this.context |= context.value;
    final ret = cb();
    this.context ^= context.value;
    return ret;
  }

  bool consumeOptionalCharacter(int code) {
    if (next.isCharacter(code)) {
      advance();
      return true;
    } else {
      return false;
    }
  }

  bool peekKeywordLet() {
    return next.isKeywordLet();
  }

  bool peekKeywordAs() {
    return next.isKeywordAs();
  }

  /// Consumes an expected character, otherwise emits an error about the missing expected character
  /// and skips over the token stream until reaching a recoverable point.
  ///
  /// See `this.error` and `this.skip` for more details.
  void expectCharacter(int code) {
    if (consumeOptionalCharacter(code)) return;
    error('Missing expected ${String.fromCharCode(code)}');
  }

  bool consumeOptionalOperator(String op) {
    if (next.isOperator(op)) {
      advance();
      return true;
    } else {
      return false;
    }
  }

  bool isAssignmentOperator(Token token) {
    return token.type == TokenType.Operator &&
        Binary.isAssignmentOperation(token.strValue);
  }

  bool validateIncrementDecrementTarget(AST operand) {
    if (!_isAction) {
      error('Bindings cannot contain assignments');
      return false;
    }

    final target = unwrapWriteTarget(operand);

    if (target is PropertyRead || target is KeyedRead) {
      return true;
    }

    if (target is! EmptyExpr) {
      if (target is SafePropertyRead || target is SafeKeyedRead) {
        error("The '?.' operator cannot be used in the assignment");
      } else {
        error('The expression cannot be used in the assignment');
      }
    }

    return false;
  }

  void expectOperator(String operator) {
    if (consumeOptionalOperator(operator)) return;
    error('Missing expected operator $operator');
  }

  String prettyPrintToken(Token tok) {
    return identical(tok, EOF) ? 'end of input' : 'token $tok';
  }

  String? expectIdentifierOrKeyword() {
    final n = next;
    if (!n.isIdentifier() && !n.isKeyword()) {
      if (n.isPrivateIdentifier()) {
        _reportErrorForPrivateIdentifier(n, 'expected identifier or keyword');
      } else {
        error(
            'Unexpected ${prettyPrintToken(n)}, expected identifier or keyword');
      }
      return null;
    }
    advance();
    return n.toString();
  }

  String expectIdentifierOrKeywordOrString() {
    final n = next;
    if (!n.isIdentifier() && !n.isKeyword() && !n.isString()) {
      if (n.isPrivateIdentifier()) {
        _reportErrorForPrivateIdentifier(
            n, 'expected identifier, keyword or string');
      } else {
        error(
            'Unexpected ${prettyPrintToken(n)}, expected identifier, keyword, or string');
      }
      return '';
    }
    advance();
    return n.toString();
  }

  AST parseChain() {
    final exprs = <AST>[];
    final start = inputIndex;
    while (index < tokens.length) {
      final expr = parsePipe();
      exprs.add(expr);

      if (consumeOptionalCharacter(chars.$SEMICOLON)) {
        if (!_isAction) {
          error('Binding expression cannot contain chained expression');
        }
        while (consumeOptionalCharacter(
            chars.$SEMICOLON)) {} // read all semicolons
      } else if (index < tokens.length) {
        final errorIndex = index;
        error("Unexpected token '$next'");
        // The `error` call above will skip ahead to the next recovery point in an attempt to
        // recover part of the expression, but that might be the token we started from which will
        // lead to an infinite loop. If that's the case, break the loop assuming that we can't
        // parse further.
        if (index == errorIndex) {
          break;
        }
      }
    }
    if (exprs.isEmpty) {
      // We have no expressions so create an empty expression that spans the entire input length
      final artificialStart = offset;
      final artificialEnd = offset + input.length;
      return EmptyExpr(
        span(artificialStart, artificialEnd),
        sourceSpan(artificialStart, artificialEnd),
      );
    }
    if (exprs.length == 1) return exprs[0];
    return Chain(span(start), sourceSpan(start), exprs);
  }

  AST parsePipe() {
    final start = inputIndex;
    var result = parseExpression();
    if (consumeOptionalOperator('|')) {
      if (_isAction) {
        error('Cannot have a pipe in an action expression');
      }

      do {
        final nameStart = inputIndex;
        var nameId = expectIdentifierOrKeyword();
        AbsoluteSourceSpan nameSpan;
        int? fullSpanEnd;
        if (nameId != null) {
          nameSpan = sourceSpan(nameStart);
        } else {
          // No valid identifier was found, so we'll assume an empty pipe name ('').
          nameId = '';

          // However, there may have been whitespace present between the pipe character and the next
          // token in the sequence (or the end of input). We want to track this whitespace so that
          // the `BindingPipe` we produce covers not just the pipe character, but any trailing
          // whitespace beyond it. Another way of thinking about this is that the zero-length name
          // is assumed to be at the end of any whitespace beyond the pipe character.
          //
          // Therefore, we push the end of the `ParseSpan` for this pipe all the way up to the
          // beginning of the next token, or until the end of input if the next token is EOF.
          fullSpanEnd = next.index != -1 ? next.index : input.length + offset;

          // The `nameSpan` for an empty pipe name is zero-length at the end of any whitespace
          // beyond the pipe character.
          nameSpan =
              ParseSpan(fullSpanEnd, fullSpanEnd).toAbsolute(absoluteOffset);
        }

        final args = <AST>[];
        while (consumeOptionalCharacter(chars.$COLON)) {
          args.add(parseExpression());

          // If there are additional expressions beyond the name, then the artificial end for the
          // name is no longer relevant.
        }
        result = BindingPipe(
          span(start),
          sourceSpan(start, fullSpanEnd),
          result,
          nameId,
          args,
          nameSpan,
        );
      } while (consumeOptionalOperator('|'));
    }

    return result;
  }

  AST parseExpression() {
    return parseConditional();
  }

  AST parseConditional() {
    final start = inputIndex;
    final result = parseLogicalOr();

    if (consumeOptionalOperator('?')) {
      final yes = parsePipe();
      AST no;
      if (!consumeOptionalCharacter(chars.$COLON)) {
        final end = inputIndex;
        final expression = _jsSubstring(input, start, end);
        error('Conditional expression $expression requires all 3 expressions');
        no = EmptyExpr(span(start), sourceSpan(start));
      } else {
        no = parsePipe();
      }
      return Conditional(span(start), sourceSpan(start), result, yes, no);
    } else {
      return result;
    }
  }

  AST parseLogicalOr() {
    // '||'
    final start = inputIndex;
    var result = parseLogicalAnd();
    while (consumeOptionalOperator('||')) {
      final right = parseLogicalAnd();
      result = Binary(span(start), sourceSpan(start), '||', result, right);
    }
    return result;
  }

  AST parseLogicalAnd() {
    // '&&'
    final start = inputIndex;
    var result = parseNullishCoalescing();
    while (consumeOptionalOperator('&&')) {
      final right = parseNullishCoalescing();
      result = Binary(span(start), sourceSpan(start), '&&', result, right);
    }
    return result;
  }

  AST parseNullishCoalescing() {
    // '??'
    final start = inputIndex;
    var result = parseEquality();
    while (consumeOptionalOperator('??')) {
      final right = parseEquality();
      result = Binary(span(start), sourceSpan(start), '??', result, right);
    }
    return result;
  }

  AST parseEquality() {
    // '==','!=','===','!=='
    final start = inputIndex;
    var result = parseRelational();
    while (next.type == TokenType.Operator) {
      final operator = next.strValue;
      switch (operator) {
        case '==':
        case '===':
        case '!=':
        case '!==':
          advance();
          final right = parseRelational();
          result =
              Binary(span(start), sourceSpan(start), operator, result, right);
          continue;
      }
      break;
    }
    return result;
  }

  AST parseRelational() {
    // '<', '>', '<=', '>=', 'in', 'instanceof'
    final start = inputIndex;
    var result = parseAdditive();
    while (next.type == TokenType.Operator ||
        next.isKeywordIn() ||
        next.isKeywordInstanceOf()) {
      final operator = next.strValue;
      switch (operator) {
        case '<':
        case '>':
        case '<=':
        case '>=':
        case 'in':
        case 'instanceof':
          advance();
          final right = parseAdditive();
          result =
              Binary(span(start), sourceSpan(start), operator, result, right);
          continue;
      }
      break;
    }
    return result;
  }

  AST parseAdditive() {
    // '+', '-'
    final start = inputIndex;
    var result = parseMultiplicative();
    while (next.type == TokenType.Operator) {
      final operator = next.strValue;
      switch (operator) {
        case '+':
        case '-':
          advance();
          final right = parseMultiplicative();
          result =
              Binary(span(start), sourceSpan(start), operator, result, right);
          continue;
      }
      break;
    }
    return result;
  }

  AST parseMultiplicative() {
    // '*', '%', '/'
    final start = inputIndex;
    var result = parseExponentiation();
    while (next.type == TokenType.Operator) {
      final operator = next.strValue;
      switch (operator) {
        case '*':
        case '%':
        case '/':
          advance();
          final right = parseExponentiation();
          result =
              Binary(span(start), sourceSpan(start), operator, result, right);
          continue;
      }
      break;
    }
    return result;
  }

  AST parseExponentiation() {
    // '**'
    final start = inputIndex;
    var result = parsePrefix();
    while (next.type == TokenType.Operator && next.strValue == '**') {
      // This aligns with Javascript semantics which require any unary operator preceeding the
      // exponentiation operation to be explicitly grouped as either applying to the base or result
      // of the exponentiation operation. Note that `++`/`--` are excluded, because JS classifies
      // them as an "update expressions" and explicitly allows them on the left-hand side of `**`
      // (e.g. `a++ ** 2` is valid, `-a ** 2` is not).
      if ((result is Unary && !Unary.isUpdateOperation(result.operator)) ||
          result is PrefixNot ||
          result is TypeofExpression ||
          result is VoidExpression) {
        error(
          'Unary operator used immediately before exponentiation expression. Parenthesis must be used to disambiguate operator precedence',
        );
      }
      advance();
      final right = parseExponentiation();
      result = Binary(span(start), sourceSpan(start), '**', result, right);
    }
    return result;
  }

  AST parsePrefix() {
    if (next.type == TokenType.Operator) {
      final start = inputIndex;
      final operator = next.strValue;
      AST result;
      switch (operator) {
        case '+':
          advance();
          result = parsePrefix();
          return Unary.createPlus(span(start), sourceSpan(start), result);
        case '-':
          advance();
          result = parsePrefix();
          return Unary.createMinus(span(start), sourceSpan(start), result);
        case '!':
          advance();
          result = parsePrefix();
          return PrefixNot(span(start), sourceSpan(start), result);
        case '++':
        case '--':
          advance();
          final operand = parsePrefix();
          return validateIncrementDecrementTarget(operand)
              ? Unary.createPrefixUpdate(
                  span(start), sourceSpan(start), operator, operand)
              : EmptyExpr(span(start), sourceSpan(start));
      }
    } else if (next.isKeywordTypeof()) {
      final start = inputIndex;
      advance();
      final result = parsePrefix();
      return TypeofExpression(span(start), sourceSpan(start), result);
    } else if (next.isKeywordVoid()) {
      final start = inputIndex;
      advance();
      final result = parsePrefix();
      return VoidExpression(span(start), sourceSpan(start), result);
    }
    return parseCallChain();
  }

  AST parseCallChain() {
    final start = inputIndex;
    var result = parsePrimary();
    while (true) {
      if (consumeOptionalCharacter(chars.$PERIOD)) {
        result = parseAccessMember(result, start, false);
      } else if (consumeOptionalOperator('?.')) {
        if (consumeOptionalCharacter(chars.$LPAREN)) {
          result = parseCall(result, start, true);
        } else {
          result = consumeOptionalCharacter(chars.$LBRACKET)
              ? parseKeyedReadOrWrite(result, start, true)
              : parseAccessMember(result, start, true);
        }
      } else if (consumeOptionalCharacter(chars.$LBRACKET)) {
        result = parseKeyedReadOrWrite(result, start, false);
      } else if (consumeOptionalCharacter(chars.$LPAREN)) {
        result = parseCall(result, start, false);
      } else if (consumeOptionalOperator('!')) {
        result = NonNullAssert(span(start), sourceSpan(start), result);
      } else if (next.isTemplateLiteralEnd()) {
        result = parseNoInterpolationTaggedTemplateLiteral(result, start);
      } else if (next.isTemplateLiteralPart()) {
        result = parseTaggedTemplateLiteral(result, start);
      } else {
        break;
      }
    }

    if (next.isOperator('++') || next.isOperator('--')) {
      // Note: we need to capture this here before we advance.
      final operator = next.strValue;
      advance();
      return validateIncrementDecrementTarget(result)
          ? Unary.createPostfixUpdate(
              span(start), sourceSpan(start), operator, result)
          : EmptyExpr(span(start), sourceSpan(start));
    }

    return result;
  }

  AST parsePrimary() {
    final start = inputIndex;
    final next = this.next;
    if (isArrowFunction()) {
      return parseArrowFunction(start);
    } else if (consumeOptionalCharacter(chars.$LPAREN)) {
      rparensExpected++;
      final result = parsePipe();
      if (!consumeOptionalCharacter(chars.$RPAREN)) {
        error('Missing closing parentheses');
        // Calling into `error` above will attempt to recover up until the next closing paren.
        // If that's the case, consume it so we can partially recover the expression.
        consumeOptionalCharacter(chars.$RPAREN);
      }
      rparensExpected--;
      return ParenthesizedExpression(span(start), sourceSpan(start), result);
    } else if (next.isKeywordNull()) {
      advance();
      return LiteralPrimitive(span(start), sourceSpan(start), null);
    } else if (next.isKeywordUndefined()) {
      advance();
      return LiteralPrimitive(span(start), sourceSpan(start), undefined);
    } else if (next.isKeywordTrue()) {
      advance();
      return LiteralPrimitive(span(start), sourceSpan(start), true);
    } else if (next.isKeywordFalse()) {
      advance();
      return LiteralPrimitive(span(start), sourceSpan(start), false);
    } else if (next.isKeywordThis()) {
      advance();
      return ThisReceiver(span(start), sourceSpan(start));
    } else if (consumeOptionalCharacter(chars.$LBRACKET)) {
      return parseLiteralArray(start);
    } else if (next.isCharacter(chars.$LBRACE)) {
      return parseLiteralMap();
    } else if (next.isIdentifier()) {
      return parseAccessMember(
        ImplicitReceiver(span(start), sourceSpan(start)),
        start,
        false,
      );
    } else if (next.isNumber()) {
      final value = next.toNumber();
      advance();
      return LiteralPrimitive(span(start), sourceSpan(start), value);
    } else if (next.isTemplateLiteralEnd()) {
      return parseNoInterpolationTemplateLiteral();
    } else if (next.isTemplateLiteralPart()) {
      return parseTemplateLiteral();
    } else if (next is StringToken && next.kind == StringTokenKind.Plain) {
      final literalValue = next.toString();
      advance();
      return LiteralPrimitive(span(start), sourceSpan(start), literalValue);
    } else if (next.isPrivateIdentifier()) {
      _reportErrorForPrivateIdentifier(next, null);
      return EmptyExpr(span(start), sourceSpan(start));
    } else if (next.isRegExpBody()) {
      return parseRegularExpressionLiteral();
    } else if (index >= tokens.length) {
      error('Unexpected end of expression: $input');
      return EmptyExpr(span(start), sourceSpan(start));
    } else {
      error('Unexpected token $next');
      return EmptyExpr(span(start), sourceSpan(start));
    }
  }

  LiteralArray parseLiteralArray(int arrayStart) {
    rbracketsExpected++;
    final elements = <AST>[];

    do {
      if (next.isOperator('...')) {
        elements.add(parseSpreadElement());
      } else if (!next.isCharacter(chars.$RBRACKET)) {
        elements.add(parsePipe());
      } else {
        break;
      }
    } while (consumeOptionalCharacter(chars.$COMMA));

    rbracketsExpected--;
    expectCharacter(chars.$RBRACKET);
    return LiteralArray(span(arrayStart), sourceSpan(arrayStart), elements);
  }

  LiteralMap parseLiteralMap() {
    final keys = <LiteralMapKey>[];
    final values = <AST>[];
    final start = inputIndex;
    expectCharacter(chars.$LBRACE);
    if (!consumeOptionalCharacter(chars.$RBRACE)) {
      rbracesExpected++;
      do {
        final keyStart = inputIndex;

        if (next.isOperator('...')) {
          advance();
          keys.add(
            LiteralMapSpreadKey(
              span: span(keyStart),
              sourceSpan: sourceSpan(keyStart),
            ),
          );
          values.add(parsePipe());
          continue;
        }

        final quoted = next.isString();
        final key = expectIdentifierOrKeywordOrString();
        final keySpan = span(keyStart);
        final keySourceSpan = sourceSpan(keyStart);
        final literalMapKey = LiteralMapPropertyKey(
          key: key,
          quoted: quoted,
          span: keySpan,
          sourceSpan: keySourceSpan,
        );
        keys.add(literalMapKey);

        // Properties with quoted keys can't use the shorthand syntax.
        if (quoted) {
          expectCharacter(chars.$COLON);
          values.add(parsePipe());
        } else if (consumeOptionalCharacter(chars.$COLON)) {
          values.add(parsePipe());
        } else {
          literalMapKey.isShorthandInitialized = true;

          values.add(
            PropertyRead(
              keySpan,
              keySourceSpan,
              keySourceSpan,
              ImplicitReceiver(keySpan, keySourceSpan),
              key,
            ),
          );
        }
      } while (consumeOptionalCharacter(chars.$COMMA) &&
          !next.isCharacter(chars.$RBRACE));
      rbracesExpected--;
      expectCharacter(chars.$RBRACE);
    }
    return LiteralMap(span(start), sourceSpan(start), keys, values);
  }

  AST parseAccessMember(AST readReceiver, int start, bool isSafe) {
    final nameStart = inputIndex;
    final id = withContext(ParseContextFlags.Writable, () {
      final id = expectIdentifierOrKeyword() ?? '';
      if (id.isEmpty) {
        error('Expected identifier for property access', readReceiver.span.end);
      }
      return id;
    });
    final nameSpan = sourceSpan(nameStart);

    if (isSafe) {
      if (isAssignmentOperator(next)) {
        advance();
        error("The '?.' operator cannot be used in the assignment");
        return EmptyExpr(span(start), sourceSpan(start));
      } else {
        return SafePropertyRead(
          span(start),
          sourceSpan(start),
          nameSpan,
          readReceiver,
          id,
        );
      }
    } else {
      if (isAssignmentOperator(next)) {
        final operation = next.strValue;

        if (!_isAction) {
          advance();
          error('Bindings cannot contain assignments');
          return EmptyExpr(span(start), sourceSpan(start));
        }
        final receiver = PropertyRead(
          span(start),
          sourceSpan(start),
          nameSpan,
          readReceiver,
          id,
        );
        advance();
        final value = parseConditional();
        return Binary(
            span(start), sourceSpan(start), operation, receiver, value);
      } else {
        return PropertyRead(
          span(start),
          sourceSpan(start),
          nameSpan,
          readReceiver,
          id,
        );
      }
    }
  }

  AST parseCall(AST receiver, int start, bool isSafe) {
    final argumentStart = inputIndex;
    rparensExpected++;
    final named = <String, AST>{};
    final args = parseCallArguments(named);
    final argumentSpan =
        span(argumentStart, inputIndex).toAbsolute(absoluteOffset);
    expectCharacter(chars.$RPAREN);
    rparensExpected--;
    final span_ = span(start);
    final sourceSpan_ = sourceSpan(start);
    return isSafe
        ? SafeCall(span_, sourceSpan_, receiver, args, argumentSpan, namedArgs: named)
        : Call(span_, sourceSpan_, receiver, args, argumentSpan, namedArgs: named);
  }

  /// The positional arguments of a call; named arguments (when
  /// [namedArguments]) go to [named].
  List<AST> parseCallArguments([Map<String, AST>? named]) {
    if (next.isCharacter(chars.$RPAREN)) {
      return [];
    }

    final positionals = <AST>[];

    do {
      // Dart calls (AngularDart templates) allow a trailing comma.
      if (namedArguments && next.isCharacter(chars.$RPAREN)) break;
      if (namedArguments && named != null && next.isIdentifier() && peek(1).isCharacter(chars.$COLON)) {
        final name = next.strValue;
        advance();
        advance();
        if (named.containsKey(name)) error("Duplicate named argument '$name'");
        named[name] = parsePipe();
        continue;
      }
      if (named != null && named.isNotEmpty) error('Positional arguments must come before named arguments');
      positionals
          .add(next.isOperator('...') ? parseSpreadElement() : parsePipe());
    } while (consumeOptionalCharacter(chars.$COMMA));

    return positionals;
  }

  SpreadElement parseSpreadElement() {
    if (!next.isOperator('...')) {
      error("Spread element must start with '...' operator");
    }

    final spreadStart = inputIndex;
    advance();
    final expression = parsePipe();
    final span_ = span(spreadStart);
    final sourceSpan_ = sourceSpan(spreadStart);
    return SpreadElement(span_, sourceSpan_, expression);
  }

  /// Parses an identifier, a keyword, a string with an optional `-` in between,
  /// and returns the string along with its absolute source span.
  TemplateBindingIdentifier expectTemplateBindingKey() {
    var result = '';
    var operatorFound = false;
    final start = currentAbsoluteOffset;
    do {
      result += expectIdentifierOrKeywordOrString();
      operatorFound = consumeOptionalOperator('-');
      if (operatorFound) {
        result += '-';
      }
    } while (operatorFound);
    return TemplateBindingIdentifier(
      source: result,
      span: AbsoluteSourceSpan(start, start + result.length),
    );
  }

  /// Parse microsyntax template expression and return a list of bindings or
  /// parsing errors in case the given expression is invalid.
  ///
  /// For example,
  /// ```html
  ///   <div *ngFor="let item of items; index as i; trackBy: func">
  /// ```
  /// contains five bindings:
  /// 1. ngFor -> null
  /// 2. item -> NgForOfContext.$implicit
  /// 3. ngForOf -> items
  /// 4. i -> NgForOfContext.index
  /// 5. ngForTrackBy -> func
  ///
  /// For a full description of the microsyntax grammar, see
  /// https://gist.github.com/mhevery/d3530294cff2e4a1b3fe15ff75d08855
  ///
  /// [templateKey] name of the microsyntax directive, like ngIf, ngFor,
  /// without the *, along with its absolute span.
  TemplateBindingParseResult parseTemplateBindings(
      TemplateBindingIdentifier templateKey) {
    final bindings = <TemplateBinding>[];

    // The first binding is for the template key itself
    // In *ngFor="let item of items", key = "ngFor", value = null
    // In *ngIf="cond | pipe", key = "ngIf", value = "cond | pipe"
    bindings.addAll(parseDirectiveKeywordBindings(templateKey));

    while (index < tokens.length) {
      // If it starts with 'let', then this must be variable declaration
      final letBinding = parseLetBinding();
      if (letBinding != null) {
        bindings.add(letBinding);
      } else {
        // Two possible cases here, either `value "as" key` or
        // "directive-keyword expression". We don't know which case, but both
        // "value" and "directive-keyword" are template binding key, so consume
        // the key first.
        final key = expectTemplateBindingKey();
        // Peek at the next token, if it is "as" then this must be variable
        // declaration.
        final binding = parseAsBinding(key);
        if (binding != null) {
          bindings.add(binding);
        } else {
          // Otherwise the key must be a directive keyword, like "of". Transform
          // the key to actual key. Eg. of -> ngForOf, trackBy -> ngForTrackBy
          key.source = templateKey.source +
              (key.source.isEmpty ? '' : key.source[0].toUpperCase()) +
              (key.source.isEmpty ? '' : key.source.substring(1));
          bindings.addAll(parseDirectiveKeywordBindings(key));
        }
      }
      consumeStatementTerminator();
    }

    return TemplateBindingParseResult(bindings, [] /* warnings */, errors);
  }

  AST parseKeyedReadOrWrite(AST receiver, int start, bool isSafe) {
    return withContext(ParseContextFlags.Writable, () {
      rbracketsExpected++;
      final key = parsePipe();
      if (key is EmptyExpr) {
        error('Key access cannot be empty');
      }
      rbracketsExpected--;
      expectCharacter(chars.$RBRACKET);
      if (isAssignmentOperator(next)) {
        final operation = next.strValue;

        if (isSafe) {
          advance();
          error("The '?.' operator cannot be used in the assignment");
        } else {
          final binaryReceiver = KeyedRead(
            span(start),
            sourceSpan(start),
            receiver,
            key,
          );
          advance();
          final value = parseConditional();
          return Binary(
            span(start),
            sourceSpan(start),
            operation,
            binaryReceiver,
            value,
          );
        }
      } else {
        return isSafe
            ? SafeKeyedRead(span(start), sourceSpan(start), receiver, key)
            : KeyedRead(span(start), sourceSpan(start), receiver, key);
      }

      return EmptyExpr(span(start), sourceSpan(start));
    });
  }

  /// Parse a directive keyword, followed by a mandatory expression.
  /// For example, "of items", "trackBy: func".
  /// The bindings are: ngForOf -> items, ngForTrackBy -> func
  /// There could be an optional "as" binding that follows the expression.
  /// For example,
  /// ```
  ///   *ngFor="let item of items | slice:0:1 as collection".
  ///                    ^^ ^^^^^^^^^^^^^^^^^ ^^^^^^^^^^^^^
  ///               keyword    bound target   optional 'as' binding
  /// ```
  ///
  /// [key] binding key, for example, ngFor, ngIf, ngForOf, along with its
  /// absolute span.
  List<TemplateBinding> parseDirectiveKeywordBindings(
      TemplateBindingIdentifier key) {
    final bindings = <TemplateBinding>[];
    consumeOptionalCharacter(chars.$COLON); // trackBy: trackByFunction
    final value = getDirectiveBoundTarget();
    var spanEnd = currentAbsoluteOffset;
    // The binding could optionally be followed by "as". For example,
    // *ngIf="cond | pipe as x". In this case, the key in the "as" binding
    // is "x" and the value is the template key itself ("ngIf"). Note that the
    // 'key' in the current context now becomes the "value" in the next binding.
    final asBinding = parseAsBinding(key);
    if (asBinding == null) {
      consumeStatementTerminator();
      spanEnd = currentAbsoluteOffset;
    }
    final sourceSpan = AbsoluteSourceSpan(key.span.start, spanEnd);
    bindings.add(ExpressionBinding(sourceSpan, key, value));
    if (asBinding != null) {
      bindings.add(asBinding);
    }
    return bindings;
  }

  /// Return the expression AST for the bound target of a directive keyword
  /// binding. For example,
  /// ```
  ///   *ngIf="condition | pipe"
  ///          ^^^^^^^^^^^^^^^^ bound target for "ngIf"
  ///   *ngFor="let item of items"
  ///                       ^^^^^ bound target for "ngForOf"
  /// ```
  ASTWithSource? getDirectiveBoundTarget() {
    if (identical(next, EOF) || peekKeywordAs() || peekKeywordLet()) {
      return null;
    }
    final ast = parsePipe(); // example: "condition | async"
    final start = ast.span.start;
    final end = ast.span.end;
    final value = _jsSubstring(input, start, end);
    return ASTWithSource(
      ast,
      value,
      _getLocation(parseSourceSpan),
      absoluteOffset + start,
      errors,
    );
  }

  /// Return the binding for a variable declared using `as`. Note that the order
  /// of the key-value pair in this declaration is reversed. For example,
  /// ```
  ///   *ngFor="let item of items; index as i"
  ///                              ^^^^^    ^
  ///                              value    key
  /// ```
  ///
  /// [value] name of the value in the declaration, "ngIf" in the example
  /// above, along with its absolute span.
  TemplateBinding? parseAsBinding(TemplateBindingIdentifier value) {
    if (!peekKeywordAs()) {
      return null;
    }
    advance(); // consume the 'as' keyword
    final key = expectTemplateBindingKey();
    consumeStatementTerminator();
    final sourceSpan =
        AbsoluteSourceSpan(value.span.start, currentAbsoluteOffset);
    return VariableBinding(sourceSpan, key, value);
  }

  /// Return the binding for a variable declared using `let`. For example,
  /// ```
  ///   *ngFor="let item of items; let i=index;"
  ///           ^^^^^^^^           ^^^^^^^^^^^
  /// ```
  /// In the first binding, `item` is bound to `NgForOfContext.$implicit`.
  /// In the second binding, `i` is bound to `NgForOfContext.index`.
  TemplateBinding? parseLetBinding() {
    if (!peekKeywordLet()) {
      return null;
    }
    final spanStart = currentAbsoluteOffset;
    advance(); // consume the 'let' keyword
    final key = expectTemplateBindingKey();
    TemplateBindingIdentifier? value;
    if (consumeOptionalOperator('=')) {
      value = expectTemplateBindingKey();
    }
    consumeStatementTerminator();
    final sourceSpan = AbsoluteSourceSpan(spanStart, currentAbsoluteOffset);
    return VariableBinding(sourceSpan, key, value);
  }

  TaggedTemplateLiteral parseNoInterpolationTaggedTemplateLiteral(
      AST tag, int start) {
    final template = parseNoInterpolationTemplateLiteral();
    return TaggedTemplateLiteral(span(start), sourceSpan(start), tag, template);
  }

  TemplateLiteral parseNoInterpolationTemplateLiteral() {
    final text = next.strValue;
    final start = inputIndex;
    advance();
    final span_ = span(start);
    final sourceSpan_ = sourceSpan(start);
    return TemplateLiteral(
      span_,
      sourceSpan_,
      [TemplateLiteralElement(span_, sourceSpan_, text)],
      [],
    );
  }

  AST parseTaggedTemplateLiteral(AST tag, int start) {
    final template = parseTemplateLiteral();
    return TaggedTemplateLiteral(span(start), sourceSpan(start), tag, template);
  }

  TemplateLiteral parseTemplateLiteral() {
    final elements = <TemplateLiteralElement>[];
    final expressions = <AST>[];
    final start = inputIndex;

    while (!identical(next, EOF)) {
      final token = next;

      if (token.isTemplateLiteralPart() || token.isTemplateLiteralEnd()) {
        final partStart = inputIndex;
        advance();
        elements.add(
          TemplateLiteralElement(
            span(partStart),
            sourceSpan(partStart),
            token.strValue,
          ),
        );
        if (token.isTemplateLiteralEnd()) {
          break;
        }
      } else if (token.isTemplateLiteralInterpolationStart()) {
        advance();
        rbracesExpected++;
        final expression = parsePipe();
        if (expression is EmptyExpr) {
          error('Template literal interpolation cannot be empty');
        }
        expressions.add(expression);
        // Expect the closing brace before decrementing `rbracesExpected` so that, if the brace is
        // missing, error recovery stops at this interpolation's brace instead of skipping the rest
        // of the literal.
        expectCharacter(chars.$RBRACE);
        rbracesExpected--;
      } else if (token.isError()) {
        // The lexer produces an error token if the template literal isn't terminated.
        // Report it directly and advance. `this.error` would skip over the same token again and
        // report it twice.
        errors.add(
          _getParseError(
            token.toString(),
            input,
            getErrorLocationText(index),
            parseSourceSpan,
          ),
        );
        advance();
      } else {
        // Skip over any leftover tokens of an interpolation that was already reported as invalid.
        advance();
      }
    }

    return TemplateLiteral(
        span(start), sourceSpan(start), elements, expressions);
  }

  AST parseRegularExpressionLiteral() {
    final bodyToken = next;
    advance();

    if (!bodyToken.isRegExpBody()) {
      return EmptyExpr(span(inputIndex), sourceSpan(inputIndex));
    }

    Token? flagsToken;

    if (next.isRegExpFlags()) {
      flagsToken = next;
      advance();
      final seenFlags = <String>{};

      for (var i = 0; i < flagsToken.strValue.length; i++) {
        final char = flagsToken.strValue[i];

        if (!_SUPPORTED_REGEX_FLAGS.contains(char)) {
          error(
            'Unsupported regular expression flag "$char". The supported flags are: ' +
                _SUPPORTED_REGEX_FLAGS.map((f) => '"$f"').join(', '),
            flagsToken.index + i,
          );
        } else if (seenFlags.contains(char)) {
          error('Duplicate regular expression flag "$char"',
              flagsToken.index + i);
        } else {
          seenFlags.add(char);
        }
      }
    }

    final start = bodyToken.index;
    final end = flagsToken != null ? flagsToken.end : bodyToken.end;

    return RegularExpressionLiteral(
      span(start, end),
      sourceSpan(start, end),
      bodyToken.strValue,
      flagsToken?.strValue,
    );
  }

  ArrowFunction parseArrowFunction(int start) {
    List<ArrowFunctionParameter> params;

    if (next.isIdentifier()) {
      final token = next;
      advance();
      params = [getArrowFunctionIdentifierArg(token)];
    } else if (next.isCharacter(chars.$LPAREN)) {
      rparensExpected++;
      advance();
      params = parseArrowFunctionParameters();
      rparensExpected--;
    } else {
      params = [];
      error('Unexpected token $next');
    }

    expectOperator('=>');
    AST body;

    if (next.isCharacter(chars.$LBRACE)) {
      error(
        'Multi-line arrow functions are not supported. If you meant to return an object literal, wrap it with parentheses.',
      );
      body = EmptyExpr(span(start), sourceSpan(start));
    } else {
      final prevFlags = parseFlags;
      parseFlags = ParseFlags
          .Action; // Arrow function can contain assignments even in a binding context.
      body = parseExpression();
      parseFlags = prevFlags;
    }

    return ArrowFunction(span(start), sourceSpan(start), params, body);
  }

  List<ArrowFunctionParameter> parseArrowFunctionParameters() {
    final params = <ArrowFunctionParameter>[];

    if (!consumeOptionalCharacter(chars.$RPAREN)) {
      while (!identical(next, EOF)) {
        if (next.isIdentifier()) {
          final token = next;
          advance();
          params.add(getArrowFunctionIdentifierArg(token));

          if (consumeOptionalCharacter(chars.$RPAREN)) {
            break;
          } else {
            expectCharacter(chars.$COMMA);
          }
        } else {
          error('Unexpected token $next');
          break;
        }
      }
    }

    return params;
  }

  ArrowFunctionParameter getArrowFunctionIdentifierArg(Token token) {
    final start = token.index + offset;
    return ArrowFunctionIdentifierParameter(
      token.strValue,
      span(start),
      sourceSpan(start),
    );
  }

  bool isArrowFunction() {
    // Scan ahead without advancing the pointer since we don't know if there is an arrow function.
    final start = index;
    final tokens = this.tokens;

    if (start > tokens.length - 2) {
      return false;
    }

    // One parameter and no parens.
    if (tokens[start].isIdentifier() && tokens[start + 1].isOperator('=>')) {
      return true;
    }

    // Multiple parenthesized params.
    if (tokens[start].isCharacter(chars.$LPAREN)) {
      var i = start + 1;

      for (; i < tokens.length; i++) {
        if (!tokens[i].isIdentifier() && !tokens[i].isCharacter(chars.$COMMA)) {
          break;
        }
      }

      return i < tokens.length - 1 &&
          tokens[i].isCharacter(chars.$RPAREN) &&
          tokens[i + 1].isOperator('=>');
    }

    return false;
  }

  /// Consume the optional statement terminator: semicolon or comma.
  void consumeStatementTerminator() {
    if (!consumeOptionalCharacter(chars.$SEMICOLON)) {
      consumeOptionalCharacter(chars.$COMMA);
    }
  }

  /// Records an error and skips over the token stream until reaching a recoverable point. See
  /// `this.skip` for more details on token skipping.
  void error(String message, [int? index]) {
    errors.add(
      _getParseError(message, input, getErrorLocationText(index ?? this.index),
          parseSourceSpan),
    );
    skip();
  }

  String getErrorLocationText(int index) {
    return index < tokens.length
        ? 'at column ${tokens[index].index + 1} in'
        : 'at the end of the expression';
  }

  /// Records an error for an unexpected private identifier being discovered.
  /// [token] Token representing a private identifier.
  /// [extraMessage] Optional additional message being appended to the error.
  void _reportErrorForPrivateIdentifier(Token token, String? extraMessage) {
    var errorMessage =
        'Private identifiers are not supported. Unexpected private identifier: $token';
    if (extraMessage != null) {
      errorMessage += ', $extraMessage';
    }
    error(errorMessage);
  }

  /// Error recovery should skip tokens until it encounters a recovery point.
  ///
  /// The following are treated as unconditional recovery points:
  ///   - end of input
  ///   - ';' (parseChain() is always the root production, and it expects a ';')
  ///   - '|' (since pipes may be chained and each pipe expression may be treated independently)
  ///
  /// The following are conditional recovery points:
  ///   - ')', '}', ']' if one of calling productions is expecting one of these symbols
  ///     - This allows skip() to recover from errors such as '(a.) + 1' allowing more of the AST to
  ///       be retained (it doesn't skip any tokens as the ')' is retained because of the '(' begins
  ///       an '(' <expr> ')' production).
  ///       The recovery points of grouping symbols must be conditional as they must be skipped if
  ///       none of the calling productions are not expecting the closing token else we will never
  ///       make progress in the case of an extraneous group closing symbol (such as a stray ')').
  ///       That is, we skip a closing symbol if we are not in a grouping production.
  ///   - Assignment in a `Writable` context
  ///     - In this context, we are able to recover after seeing the `=` operator, which
  ///       signals the presence of an independent rvalue expression following the `=` operator.
  ///
  /// If a production expects one of these token it increments the corresponding nesting count,
  /// and then decrements it just prior to checking if the token is in the input.
  void skip() {
    var n = next;
    while (index < tokens.length &&
        !n.isCharacter(chars.$SEMICOLON) &&
        !n.isOperator('|') &&
        (rparensExpected <= 0 || !n.isCharacter(chars.$RPAREN)) &&
        (rbracesExpected <= 0 || !n.isCharacter(chars.$RBRACE)) &&
        (rbracketsExpected <= 0 || !n.isCharacter(chars.$RBRACKET)) &&
        ((context & ParseContextFlags.Writable.value) == 0 ||
            !isAssignmentOperator(n))) {
      if (next.isError()) {
        errors.add(
          _getParseError(
            next.toString(),
            input,
            getErrorLocationText(next.index),
            parseSourceSpan,
          ),
        );
      }
      advance();
      n = next;
    }
  }
}

ParseError _getParseError(
  String message,
  String input,
  String locationText,
  ParseSourceSpan parseSourceSpan,
) {
  if (locationText.isNotEmpty) {
    locationText = ' $locationText ';
  }
  final location = _getLocation(parseSourceSpan);
  final error = 'Parser Error: $message$locationText[$input] in $location';
  return ParseError(parseSourceSpan, error);
}

class _SimpleExpressionChecker extends RecursiveAstVisitor {
  final List<String> errors = [];

  @override
  dynamic visitPipe(BindingPipe ast, dynamic context) {
    errors.add('pipes');
  }
}

/// Computes the real offset in the original template for indexes in an interpolation.
///
/// Because templates can have encoded HTML entities and the input passed to the parser at this stage
/// of the compiler is the _decoded_ value, we need to compute the real offset using the original
/// encoded values in the interpolated tokens. Note that this is only a special case handling for
/// `MlParserTokenType.ENCODED_ENTITY` token types. All other interpolated tokens are expected to
/// have parts which exactly match the input string for parsing the interpolation.
///
/// [interpolatedTokens] The tokens for the interpolated value.
///
/// Returns a map of index locations in the decoded template to indexes in the original template
Map<int, int> _getIndexMapForOriginalTemplate(
  List<ExpressionInterpolatedToken> interpolatedTokens,
) {
  final offsetMap = <int, int>{};
  var consumedInOriginalTemplate = 0;
  var consumedInInput = 0;
  var tokenIndex = 0;
  while (tokenIndex < interpolatedTokens.length) {
    final currentToken = interpolatedTokens[tokenIndex];
    if (currentToken.isEncodedEntity) {
      final decoded = currentToken.parts[0];
      final encoded = currentToken.parts[1];
      consumedInOriginalTemplate += encoded.length;
      consumedInInput += decoded.length;
    } else {
      final lengthOfParts = currentToken.parts
          .fold<int>(0, (sum, current) => sum + current.length);
      consumedInInput += lengthOfParts;
      consumedInOriginalTemplate += lengthOfParts;
    }
    offsetMap[consumedInInput] = consumedInOriginalTemplate;
    tokenIndex++;
  }
  return offsetMap;
}

/// JS `String.prototype.substring` semantics (clamps indices and swaps them if needed).
String _jsSubstring(String s, int start, int end) {
  start = start.clamp(0, s.length);
  end = end.clamp(0, s.length);
  return start <= end ? s.substring(start, end) : s.substring(end, start);
}
