// Ported from angular/packages/compiler/src/ml_parser/lexer.ts

import '../chars.dart' as chars;
import '../parse_util.dart';
import 'entities.dart';
import 'tags.dart';
import 'tokens.dart';

class TokenizeResult {
  TokenizeResult(this.tokens, this.errors, this.nonNormalizedIcuExpressions);

  List<Token> tokens;
  List<ParseError> errors;
  List<Token> nonNormalizedIcuExpressions;
}

class LexerRange {
  const LexerRange({
    required this.startPos,
    required this.startLine,
    required this.startCol,
    required this.endPos,
  });

  final int startPos;
  final int startLine;
  final int startCol;
  final int endPos;
}

/// Options that modify how the text is tokenized.
class TokenizeOptions {
  const TokenizeOptions({
    this.tokenizeExpansionForms,
    this.range,
    this.escapedString,
    this.i18nNormalizeLineEndingsInICUs,
    this.leadingTriviaChars,
    this.preserveLineEndings,
    this.tokenizeBlocks,
    this.tokenizeLet,
  });

  /// Whether to tokenize ICU messages (considered as text nodes when false).
  final bool? tokenizeExpansionForms;

  /// The start and end point of the text to parse within the `source` string.
  /// The entire `source` string is parsed if this is not provided.
  final LexerRange? range;

  /// If this text is stored in a JavaScript string, then we have to deal with escape sequences.
  ///
  /// **Example 1:**
  ///
  /// ```
  /// "abc\"def\nghi"
  /// ```
  ///
  /// - The `\"` must be converted to `"`.
  /// - The `\n` must be converted to a new line character in a token,
  ///   but it should not increment the current line for source mapping.
  ///
  /// **Example 2:**
  ///
  /// ```
  /// "abc\
  ///  def"
  /// ```
  ///
  /// The line continuation (`\` followed by a newline) should be removed from a token
  /// but the new line should increment the current line for source mapping.
  final bool? escapedString;

  /// If this text is stored in an external template (e.g. via `templateUrl`) then we need to decide
  /// whether or not to normalize the line-endings (from `\r\n` to `\n`) when processing ICU
  /// expressions.
  ///
  /// If `true` then we will normalize ICU expression line endings.
  /// The default is `false`, but this will be switched in a future major release.
  final bool? i18nNormalizeLineEndingsInICUs;

  /// An array of characters that should be considered as leading trivia.
  /// Leading trivia are characters that are not important to the developer, and so should not be
  /// included in source-map segments.  A common example is whitespace.
  final List<String>? leadingTriviaChars;

  /// If true, do not convert CRLF to LF.
  final bool? preserveLineEndings;

  /// Whether to tokenize @ block syntax. Otherwise considered text,
  /// or ICU tokens if `tokenizeExpansionForms` is enabled.
  final bool? tokenizeBlocks;

  /// Whether to tokenize the `@let` syntax. Otherwise will be considered either
  /// text or an incomplete block, depending on whether `tokenizeBlocks` is enabled.
  final bool? tokenizeLet;

  /// Equivalent of the TS object spread `{...options, key: value}`.
  TokenizeOptions copyWith({
    bool? tokenizeExpansionForms,
    LexerRange? range,
    bool? escapedString,
    bool? i18nNormalizeLineEndingsInICUs,
    List<String>? leadingTriviaChars,
    bool? preserveLineEndings,
    bool? tokenizeBlocks,
    bool? tokenizeLet,
  }) {
    return TokenizeOptions(
      tokenizeExpansionForms:
          tokenizeExpansionForms ?? this.tokenizeExpansionForms,
      range: range ?? this.range,
      escapedString: escapedString ?? this.escapedString,
      i18nNormalizeLineEndingsInICUs:
          i18nNormalizeLineEndingsInICUs ?? this.i18nNormalizeLineEndingsInICUs,
      leadingTriviaChars: leadingTriviaChars ?? this.leadingTriviaChars,
      preserveLineEndings: preserveLineEndings ?? this.preserveLineEndings,
      tokenizeBlocks: tokenizeBlocks ?? this.tokenizeBlocks,
      tokenizeLet: tokenizeLet ?? this.tokenizeLet,
    );
  }
}

TokenizeResult tokenize(
  String source,
  String url,
  TagDefinition Function(String tagName) getTagDefinition, [
  TokenizeOptions options = const TokenizeOptions(),
]) {
  final tokenizer =
      _Tokenizer(ParseSourceFile(source, url), getTagDefinition, options);
  tokenizer.tokenize();
  return TokenizeResult(
    _mergeTextTokens(tokenizer.tokens),
    tokenizer.errors,
    tokenizer.nonNormalizedIcuExpressions,
  );
}

final RegExp _CR_OR_CRLF_REGEXP = RegExp(r'\r\n?');

String _unexpectedCharacterErrorMsg(int charCode) {
  final char = charCode == chars.$EOF ? 'EOF' : String.fromCharCode(charCode);
  return 'Unexpected character "$char"';
}

String _unknownEntityErrorMsg(String entitySrc) {
  return 'Unknown entity "$entitySrc" - use the "&#<decimal>;" or  "&#x<hex>;" syntax';
}

String _unparsableEntityErrorMsg(
    CharacterReferenceType type, String entityStr) {
  return 'Unable to parse entity "$entityStr" - ${type.value} character reference entities must end with ";"';
}

enum CharacterReferenceType {
  HEX('hexadecimal'),
  DEC('decimal');

  const CharacterReferenceType(this.value);

  final String value;
}

const List<String> _SUPPORTED_BLOCKS = [
  '@if',
  '@else', // Covers `@else if` as well
  '@for',
  '@switch',
  '@case',
  '@default',
  '@empty',
  '@defer',
  '@placeholder',
  '@loading',
  '@boundary',
  '@error',
  '@content',
];

const String _INTERPOLATION_START = '{{';
const String _INTERPOLATION_END = '}}';

final RegExp _DEFAULT_NEVER_PATTERN = RegExp(r'^default[^\S\r\n]+never');

final RegExp _ELSE_IF_PATTERN = RegExp(r'^else[^\S\r\n]+if');

// See https://www.w3.org/TR/html51/syntax.html#writing-html-documents
class _Tokenizer {
  /// @param _file The html source file being tokenized.
  /// @param _getTagDefinition A function that will retrieve a tag definition for a given tag name.
  /// @param options Configuration of the tokenization.
  _Tokenizer(
    ParseSourceFile file,
    this._getTagDefinition,
    TokenizeOptions options,
  ) {
    _tokenizeIcu = options.tokenizeExpansionForms ?? false;
    _leadingTriviaCodePoints = options.leadingTriviaChars
        ?.map((c) => c.isEmpty ? 0 : c.runes.first)
        .toList();
    final range = options.range ??
        LexerRange(
          endPos: file.content.length,
          startPos: 0,
          startLine: 0,
          startCol: 0,
        );
    _cursor = (options.escapedString ?? false)
        ? EscapedCharacterCursor(file, range)
        : PlainCharacterCursor(file, range);
    _preserveLineEndings = options.preserveLineEndings ?? false;
    _i18nNormalizeLineEndingsInICUs =
        options.i18nNormalizeLineEndingsInICUs ?? false;
    _tokenizeBlocks = options.tokenizeBlocks ?? true;
    _tokenizeLet = options.tokenizeLet ?? true;
    try {
      _cursor.init();
    } catch (e, st) {
      _handleError(e, st);
    }
  }

  final TagDefinition Function(String tagName) _getTagDefinition;
  late CharacterCursor _cursor;
  late bool _tokenizeIcu;
  List<int>? _leadingTriviaCodePoints;
  CharacterCursor? _currentTokenStart;
  TokenType? _currentTokenType;
  final List<TokenType> _expansionCaseStack = [];
  bool _inInterpolation = false;
  late final bool _preserveLineEndings;
  late final bool _i18nNormalizeLineEndingsInICUs;
  late final bool _tokenizeBlocks;
  late final bool _tokenizeLet;
  final List<Token> tokens = [];
  final List<ParseError> errors = [];
  final List<Token> nonNormalizedIcuExpressions = [];

  String _processCarriageReturns(String content) {
    if (_preserveLineEndings) {
      return content;
    }
    // https://www.w3.org/TR/html51/syntax.html#preprocessing-the-input-stream
    // In order to keep the original position in the source, we can not
    // pre-process it.
    // Instead CRs are processed right before instantiating the tokens.
    return content.replaceAll(_CR_OR_CRLF_REGEXP, '\n');
  }

  void tokenize() {
    while (_cursor.peek() != chars.$EOF) {
      final start = _cursor.clone();
      try {
        if (_attemptCharCode(chars.$LT)) {
          if (_attemptCharCode(chars.$BANG)) {
            if (_attemptCharCode(chars.$LBRACKET)) {
              _consumeCdata(start);
            } else if (_attemptCharCode(chars.$MINUS)) {
              _consumeComment(start);
            } else {
              _consumeDocType(start);
            }
          } else if (_attemptCharCode(chars.$SLASH)) {
            _consumeTagClose(start);
          } else if (_attemptCharCode(chars.$QUESTION)) {
            _consumeProcessingInstruction(start);
          } else {
            _consumeTagOpen(start);
          }
        } else if (_tokenizeLet &&
            // Use `peek` instead of `attempCharCode` since we
            // don't want to advance in case it's not `@let`.
            _cursor.peek() == chars.$AT &&
            !_inInterpolation &&
            _isLetStart()) {
          _consumeLetDeclaration(start);
        } else if (_tokenizeBlocks && _isBlockStart()) {
          _consumeBlockStart(start);
        } else if (_tokenizeBlocks &&
            !_inInterpolation &&
            !_isInExpansionCase() &&
            !_isInExpansionForm() &&
            _attemptCharCode(chars.$RBRACE)) {
          _consumeBlockEnd(start);
        } else if (!(_tokenizeIcu && _tokenizeExpansionForm())) {
          // In (possibly interpolated) text the end of the text is given by `isTextEnd()`, while
          // the premature end of an interpolation is given by the start of a new HTML element.
          _consumeWithInterpolation(
            TokenType.TEXT,
            TokenType.INTERPOLATION,
            () => _isTextEnd(),
            () => _isTagStart(),
          );
        }
      } catch (e, st) {
        _handleError(e, st);
      }
    }
    _beginToken(TokenType.EOF);
    _endToken([]);
  }

  String _getBlockName() {
    // This allows us to capture up something like `@else if`, but not `@ if`.
    var spacesInNameAllowed = false;
    final nameCursor = _cursor.clone();

    _attemptCharCodeUntilFn((code) {
      if (chars.isWhitespace(code)) {
        return !spacesInNameAllowed;
      }
      if (_isBlockNameChar(code)) {
        spacesInNameAllowed = true;
        return false;
      }
      return true;
    });

    var result = _cursor.getChars(nameCursor).trim();

    // Normalize whitespaces.
    if (_ELSE_IF_PATTERN.hasMatch(result)) {
      result = 'else if';
    } else if (_DEFAULT_NEVER_PATTERN.hasMatch(result)) {
      result = 'default never';
    }

    return result;
  }

  void _consumeBlockStart(CharacterCursor start) {
    _requireCharCode(chars.$AT);
    _beginToken(TokenType.BLOCK_OPEN_START, start);
    final startToken = _endToken([_getBlockName()]);

    if (_cursor.peek() == chars.$LPAREN) {
      // Advance past the opening paren.
      _cursor.advance();
      // Capture the parameters.
      _consumeBlockParameters();
      // Allow spaces before the closing paren.
      _attemptCharCodeUntilFn(_isNotWhitespace);

      if (_attemptCharCode(chars.$RPAREN)) {
        // Allow spaces after the paren.
        _attemptCharCodeUntilFn(_isNotWhitespace);
      } else {
        startToken.type = TokenType.INCOMPLETE_BLOCK_OPEN;
        return;
      }
    }

    if (startToken.parts[0] == 'default never' &&
        _attemptCharCode(chars.$SEMICOLON)) {
      _beginToken(TokenType.BLOCK_OPEN_END);
      _endToken([]);
      _beginToken(TokenType.BLOCK_CLOSE);
      _endToken([]);
      return;
    }

    if (_attemptCharCode(chars.$LBRACE)) {
      _beginToken(TokenType.BLOCK_OPEN_END);
      _endToken([]);
    } else if (_isBlockStart() &&
        (startToken.parts[0] == 'case' || startToken.parts[0] == 'default')) {
      // We only allow @case statements to be consecutive without a block in between.
      _beginToken(TokenType.BLOCK_OPEN_END);
      _endToken([]);
      _beginToken(TokenType.BLOCK_CLOSE);
      _endToken([]);
    } else {
      startToken.type = TokenType.INCOMPLETE_BLOCK_OPEN;
    }
  }

  void _consumeBlockEnd(CharacterCursor start) {
    _beginToken(TokenType.BLOCK_CLOSE, start);
    _endToken([]);
  }

  void _consumeBlockParameters() {
    // Trim the whitespace until the first parameter.
    _attemptCharCodeUntilFn(_isBlockParameterChar);

    while (_cursor.peek() != chars.$RPAREN && _cursor.peek() != chars.$EOF) {
      _beginToken(TokenType.BLOCK_PARAMETER);
      final start = _cursor.clone();
      int? inQuote;
      var openParens = 0;

      // Consume the parameter until the next semicolon or brace.
      // Note that we skip over semicolons/braces inside of strings.
      while ((_cursor.peek() != chars.$SEMICOLON &&
              _cursor.peek() != chars.$EOF) ||
          inQuote != null) {
        final char = _cursor.peek();

        // Skip to the next character if it was escaped.
        if (char == chars.$BACKSLASH) {
          _cursor.advance();
        } else if (char == inQuote) {
          inQuote = null;
        } else if (inQuote == null && chars.isQuote(char)) {
          inQuote = char;
        } else if (char == chars.$LPAREN && inQuote == null) {
          openParens++;
        } else if (char == chars.$RPAREN && inQuote == null) {
          if (openParens == 0) {
            break;
          } else if (openParens > 0) {
            openParens--;
          }
        }

        _cursor.advance();
      }

      _endToken([_cursor.getChars(start)]);

      // Skip to the next parameter.
      _attemptCharCodeUntilFn(_isBlockParameterChar);
    }
  }

  void _consumeLetDeclaration(CharacterCursor start) {
    _requireStr('@let');
    _beginToken(TokenType.LET_START, start);

    // Require at least one white space after the `@let`.
    if (chars.isWhitespace(_cursor.peek())) {
      _attemptCharCodeUntilFn(_isNotWhitespace);
    } else {
      final token = _endToken([_cursor.getChars(start)]);
      token.type = TokenType.INCOMPLETE_LET;
      return;
    }

    final startToken = _endToken([_getLetDeclarationName()]);

    // Skip over white space before the equals character.
    _attemptCharCodeUntilFn(_isNotWhitespace);

    // Expect an equals sign.
    if (!_attemptCharCode(chars.$EQ)) {
      startToken.type = TokenType.INCOMPLETE_LET;
      return;
    }

    // Skip spaces after the equals.
    _attemptCharCodeUntilFn(
        (code) => _isNotWhitespace(code) && !chars.isNewLine(code));
    _consumeLetDeclarationValue();

    // Terminate the `@let` with a semicolon.
    final endChar = _cursor.peek();
    if (endChar == chars.$SEMICOLON) {
      _beginToken(TokenType.LET_END);
      _cursor.advance();
      _endToken([]);
    } else {
      startToken.type = TokenType.INCOMPLETE_LET;
      startToken.sourceSpan = _cursor.getSpan(start);
    }
  }

  String _getLetDeclarationName() {
    final nameCursor = _cursor.clone();
    var allowDigit = false;

    _attemptCharCodeUntilFn((code) {
      if (chars.isAsciiLetter(code) ||
          code == chars.$$ ||
          code == chars.$_ ||
          // `@let` names can't start with a digit, but digits are valid anywhere else in the name.
          (allowDigit && chars.isDigit(code))) {
        allowDigit = true;
        return false;
      }
      return true;
    });

    return _cursor.getChars(nameCursor).trim();
  }

  void _consumeLetDeclarationValue() {
    final start = _cursor.clone();
    _beginToken(TokenType.LET_VALUE, start);
    _attemptUntilIgnoreQuotes((char) =>
        char ==
        chars.$SEMICOLON); // `@let` declarations terminate with a semicolon.
    _endToken([_cursor.getChars(start)]);
  }

  /// @returns whether an ICU token has been created
  /// @internal
  bool _tokenizeExpansionForm() {
    if (_isExpansionFormStart()) {
      _consumeExpansionFormStart();
      return true;
    }

    if (_isExpansionCaseStart(_cursor.peek()) && _isInExpansionForm()) {
      _consumeExpansionCaseStart();
      return true;
    }

    if (_cursor.peek() == chars.$RBRACE) {
      if (_isInExpansionCase()) {
        _consumeExpansionCaseEnd();
        return true;
      }

      if (_isInExpansionForm()) {
        _consumeExpansionFormEnd();
        return true;
      }
    }

    return false;
  }

  void _beginToken(TokenType type, [CharacterCursor? start]) {
    _currentTokenStart = start ?? _cursor.clone();
    _currentTokenType = type;
  }

  Token _endToken(List<String> parts, [CharacterCursor? end]) {
    final currentTokenStart = _currentTokenStart;
    if (currentTokenStart == null) {
      throw ParseError(
        _cursor.getSpan(end),
        'Programming error - attempted to end a token when there was no start to the token',
      );
    }
    final currentTokenType = _currentTokenType;
    if (currentTokenType == null) {
      throw ParseError(
        _cursor.getSpan(currentTokenStart),
        'Programming error - attempted to end a token which has no token type',
      );
    }
    final token = Token(
      currentTokenType,
      parts,
      (end ?? _cursor).getSpan(currentTokenStart, _leadingTriviaCodePoints),
    );
    tokens.add(token);
    _currentTokenStart = null;
    _currentTokenType = null;
    return token;
  }

  ParseError _createError(String msg, ParseSourceSpan span) {
    if (_isInExpansionForm()) {
      msg +=
          ' (Do you have an unescaped "{" in your template? Use "{{ \'{\' }}") to escape it.)';
    }
    final error = ParseError(span, msg);
    _currentTokenStart = null;
    _currentTokenType = null;
    return error;
  }

  void _handleError(Object e, StackTrace st) {
    if (e is CursorError) {
      e = _createError(e.msg, _cursor.getSpan(e.cursor));
    }
    if (e is ParseError) {
      errors.add(e);
    } else {
      Error.throwWithStackTrace(e, st);
    }
  }

  bool _attemptCharCode(int charCode) {
    if (_cursor.peek() == charCode) {
      _cursor.advance();
      return true;
    }
    return false;
  }

  bool _attemptCharCodeCaseInsensitive(int charCode) {
    if (_compareCharCodeCaseInsensitive(_cursor.peek(), charCode)) {
      _cursor.advance();
      return true;
    }
    return false;
  }

  void _requireCharCode(int charCode) {
    final location = _cursor.clone();
    if (!_attemptCharCode(charCode)) {
      throw _createError(
        _unexpectedCharacterErrorMsg(_cursor.peek()),
        _cursor.getSpan(location),
      );
    }
  }

  bool _attemptStr(String chars) {
    final len = chars.length;
    if (_cursor.charsLeft() < len) {
      return false;
    }
    final initialPosition = _cursor.clone();
    for (var i = 0; i < len; i++) {
      if (!_attemptCharCode(chars.codeUnitAt(i))) {
        // If attempting to parse the string fails, we want to reset the parser
        // to where it was before the attempt
        _cursor = initialPosition;
        return false;
      }
    }
    return true;
  }

  bool _attemptStrCaseInsensitive(String chars) {
    for (var i = 0; i < chars.length; i++) {
      if (!_attemptCharCodeCaseInsensitive(chars.codeUnitAt(i))) {
        return false;
      }
    }
    return true;
  }

  void _requireStr(String chars) {
    final location = _cursor.clone();
    if (!_attemptStr(chars)) {
      throw _createError(
        _unexpectedCharacterErrorMsg(_cursor.peek()),
        _cursor.getSpan(location),
      );
    }
  }

  void _attemptCharCodeUntilFn(bool Function(int code) predicate) {
    while (!predicate(_cursor.peek())) {
      _cursor.advance();
    }
  }

  void _requireCharCodeUntilFn(bool Function(int code) predicate, int len) {
    final start = _cursor.clone();
    _attemptCharCodeUntilFn(predicate);
    if (_cursor.diff(start) < len) {
      throw _createError(
        _unexpectedCharacterErrorMsg(_cursor.peek()),
        _cursor.getSpan(start),
      );
    }
  }

  void _attemptUntilChar(int char) {
    while (_cursor.peek() != char) {
      _cursor.advance();
    }
  }

  void _attemptUntilIgnoreQuotes(bool Function(int code) predicate) {
    while (_cursor.peek() != chars.$EOF) {
      final char = _cursor.peek();

      if (predicate(char)) {
        break;
      }

      if (chars.isQuote(char)) {
        _cursor.advance();
        _attemptCharCodeUntilFn((inner) {
          if (inner == chars.$BACKSLASH) {
            _cursor.advance();
            return false;
          }
          return inner == char;
        });
      }

      _cursor.advance();
    }
  }

  String _readChar() {
    // Don't rely upon reading directly from `_input` as the actual char value
    // may have been generated from an escape sequence.
    final char = String.fromCharCode(_cursor.peek());
    _cursor.advance();
    return char;
  }

  bool _peekStr(String chars) {
    final len = chars.length;
    if (_cursor.charsLeft() < len) {
      return false;
    }
    final cursor = _cursor.clone();
    for (var i = 0; i < len; i++) {
      if (cursor.peek() != chars.codeUnitAt(i)) {
        return false;
      }
      cursor.advance();
    }
    return true;
  }

  bool _isBlockStart() {
    return _cursor.peek() == chars.$AT &&
        _SUPPORTED_BLOCKS.any((blockName) => _peekStr(blockName));
  }

  bool _isLetStart() {
    return _cursor.peek() == chars.$AT && _peekStr('@let');
  }

  void _consumeEntity(TokenType textTokenType) {
    _beginToken(TokenType.ENCODED_ENTITY);
    final start = _cursor.clone();
    _cursor.advance();
    if (_attemptCharCode(chars.$HASH)) {
      final isHex = _attemptCharCode(chars.$x) || _attemptCharCode(chars.$X);
      final codeStart = _cursor.clone();
      _attemptCharCodeUntilFn(_isDigitEntityEnd);
      if (_cursor.peek() != chars.$SEMICOLON) {
        // Advance cursor to include the peeked character in the string provided to the error
        // message.
        _cursor.advance();
        final entityType =
            isHex ? CharacterReferenceType.HEX : CharacterReferenceType.DEC;
        throw _createError(
          _unparsableEntityErrorMsg(entityType, _cursor.getChars(start)),
          _cursor.getSpan(),
        );
      }
      final strNum = _cursor.getChars(codeStart);
      _cursor.advance();
      // TS: `String.fromCodePoint(parseInt(strNum, isHex ? 16 : 10))` inside a
      // try/catch; `fromCodePoint` throws a RangeError for NaN / out of range.
      final charCode = _jsParseInt(strNum, isHex ? 16 : 10);
      if (charCode == null || charCode > 0x10FFFF) {
        throw _createError(
          _unknownEntityErrorMsg(_cursor.getChars(start)),
          _cursor.getSpan(),
        );
      }
      _endToken([String.fromCharCode(charCode), _cursor.getChars(start)]);
    } else {
      final nameStart = _cursor.clone();
      _attemptCharCodeUntilFn(_isNamedEntityEnd);
      if (_cursor.peek() != chars.$SEMICOLON) {
        // No semicolon was found so abort the encoded entity token that was in progress, and treat
        // this as a text token
        _beginToken(textTokenType, start);
        _cursor = nameStart;
        _endToken(['&']);
      } else {
        final name = _cursor.getChars(nameStart);
        _cursor.advance();
        final char = NAMED_ENTITIES[name];
        if (char == null || char.isEmpty) {
          throw _createError(
              _unknownEntityErrorMsg(name), _cursor.getSpan(start));
        }
        _endToken([char, '&$name;']);
      }
    }
  }

  void _consumeRawText(
      bool consumeEntities, bool Function() endMarkerPredicate) {
    _beginToken(
        consumeEntities ? TokenType.ESCAPABLE_RAW_TEXT : TokenType.RAW_TEXT);
    final parts = <String>[];
    while (true) {
      final tagCloseStart = _cursor.clone();
      final foundEndMarker = endMarkerPredicate();
      _cursor = tagCloseStart;
      if (foundEndMarker) {
        break;
      }
      if (consumeEntities && _cursor.peek() == chars.$AMPERSAND) {
        _endToken([_processCarriageReturns(parts.join())]);
        parts.clear();
        _consumeEntity(TokenType.ESCAPABLE_RAW_TEXT);
        _beginToken(TokenType.ESCAPABLE_RAW_TEXT);
      } else {
        parts.add(_readChar());
      }
    }
    _endToken([_processCarriageReturns(parts.join())]);
  }

  void _consumeComment(CharacterCursor start) {
    _beginToken(TokenType.COMMENT_START, start);
    _requireCharCode(chars.$MINUS);
    _endToken([]);
    _consumeRawText(false, () => _attemptStr('-->'));
    _beginToken(TokenType.COMMENT_END);
    _requireStr('-->');
    _endToken([]);
  }

  void _consumeCdata(CharacterCursor start) {
    _beginToken(TokenType.CDATA_START, start);
    _requireStr('CDATA[');
    _endToken([]);
    _consumeRawText(false, () => _attemptStr(']]>'));
    _beginToken(TokenType.CDATA_END);
    _requireStr(']]>');
    _endToken([]);
  }

  void _consumeDocType(CharacterCursor start) {
    _beginToken(TokenType.DOC_TYPE, start);
    final contentStart = _cursor.clone();
    _attemptUntilChar(chars.$GT);
    final content = _cursor.getChars(contentStart);
    _cursor.advance();
    _endToken([content]);
  }

  void _consumeProcessingInstruction(CharacterCursor start) {
    _beginToken(TokenType.PROCESSING_INSTRUCTION, start);
    final contentStart = _cursor.clone();
    _attemptUntilIgnoreQuotes(
        (char) => char == chars.$QUESTION || char == chars.$GT);
    final endChar = _cursor.peek();
    final content = _cursor.getChars(contentStart);
    _cursor.advance();

    if (endChar == chars.$QUESTION) {
      _requireCharCode(chars.$GT);
    }

    _endToken([content]);
  }

  List<String> _consumePrefixAndName(bool Function(int code) endPredicate) {
    final nameOrPrefixStart = _cursor.clone();
    var prefix = '';
    while (_cursor.peek() != chars.$COLON && !_isPrefixEnd(_cursor.peek())) {
      _cursor.advance();
    }
    CharacterCursor nameStart;
    if (_cursor.peek() == chars.$COLON && _cursor.diff(nameOrPrefixStart) > 0) {
      prefix = _cursor.getChars(nameOrPrefixStart);
      _cursor.advance();
      nameStart = _cursor.clone();
    } else {
      nameStart = nameOrPrefixStart;
    }
    _requireCharCodeUntilFn(endPredicate, prefix == '' ? 0 : 1);
    final name = _cursor.getChars(nameStart);
    return [prefix, name];
  }

  void _consumeSingleLineComment(CharacterCursor start) {
    final contentStart = _cursor.clone();
    _attemptCharCodeUntilFn(
        (code) => chars.isNewLine(code) || code == chars.$EOF);

    final spanEnd = _cursor.clone();
    final content = spanEnd.getChars(contentStart);

    _beginToken(TokenType.IN_ELEMENT_COMMENT, start);
    _endToken([content, 'single'], spanEnd);

    _attemptCharCodeUntilFn(_isNotWhitespace);
  }

  void _consumeMultiLineComment(CharacterCursor start) {
    final contentStart = _cursor.clone();
    _attemptCharCodeUntilFn((code) {
      if (code == chars.$EOF) {
        return true;
      }
      if (code == chars.$STAR) {
        final next = _cursor.clone();
        next.advance();
        return next.peek() == chars.$SLASH;
      }
      return false;
    });

    final contentEnd = _cursor.clone();
    final content = contentEnd.getChars(contentStart);

    var spanEnd = contentEnd;
    if (_attemptStr('*/')) {
      spanEnd = _cursor.clone();
      _attemptCharCodeUntilFn(_isNotWhitespace);
    }

    _beginToken(TokenType.IN_ELEMENT_COMMENT, start);
    _endToken([content, 'multi'], spanEnd);
  }

  void _consumeTagOpen(CharacterCursor start) {
    String tagName;
    String prefix;
    Token? openToken;

    try {
      if (!chars.isAsciiLetter(_cursor.peek())) {
        throw _createError(
          _unexpectedCharacterErrorMsg(_cursor.peek()),
          _cursor.getSpan(start),
        );
      }

      openToken = _consumeTagOpenStart(start);
      prefix = openToken.parts[0];
      tagName = openToken.parts[1];
      _attemptCharCodeUntilFn(_isNotWhitespace);

      while (true) {
        final commentStart = _cursor.clone();
        if (_attemptStr('//')) {
          _consumeSingleLineComment(commentStart);
          continue;
        }

        if (_attemptStr('/*')) {
          _consumeMultiLineComment(commentStart);
          continue;
        }

        if (_isAttributeTerminator(_cursor.peek())) {
          break;
        }

        _consumeAttribute();
      }

      _consumeTagOpenEnd();
    } on ParseError {
      if (openToken != null) {
        // We errored before we could close the opening tag, so it is incomplete.
        openToken.type = TokenType.INCOMPLETE_TAG_OPEN;
      } else {
        // When the start tag is invalid, assume we want a "<" as text.
        // Back to back text tokens are merged at the end.
        _beginToken(TokenType.TEXT, start);
        _endToken(['<']);
      }
      return;
    }

    final contentTokenType = _getTagDefinition(tagName).getContentType(prefix);

    if (contentTokenType == TagContentType.RAW_TEXT) {
      _consumeRawTextWithTagClose(openToken, tagName, false);
    } else if (contentTokenType == TagContentType.ESCAPABLE_RAW_TEXT) {
      _consumeRawTextWithTagClose(openToken, tagName, true);
    }
  }

  void _consumeRawTextWithTagClose(
    TagOpenStartToken openToken,
    String tagName,
    bool consumeEntities,
  ) {
    _consumeRawText(consumeEntities, () {
      if (!_attemptCharCode(chars.$LT)) return false;
      if (!_attemptCharCode(chars.$SLASH)) return false;
      _attemptCharCodeUntilFn(_isNotWhitespace);
      if (!_attemptStrCaseInsensitive(tagName)) return false;
      _attemptCharCodeUntilFn(_isNotWhitespace);
      return _attemptCharCode(chars.$GT);
    });
    _beginToken(TokenType.TAG_CLOSE);
    _requireCharCodeUntilFn((code) => code == chars.$GT, 3);
    _cursor.advance(); // Consume the `>`
    _endToken(openToken.parts);
  }

  TagOpenStartToken _consumeTagOpenStart(CharacterCursor start) {
    _beginToken(TokenType.TAG_OPEN_START, start);
    final parts = _consumePrefixAndName(_isNameEnd);
    return _endToken(parts);
  }

  void _consumeAttribute() {
    _consumeAttributeName();
    _attemptCharCodeUntilFn(_isNotWhitespace);
    if (_attemptCharCode(chars.$EQ)) {
      _attemptCharCodeUntilFn(_isNotWhitespace);
      _consumeAttributeValue();
    }
    _attemptCharCodeUntilFn(_isNotWhitespace);
  }

  void _consumeAttributeName() {
    final attrNameStart = _cursor.peek();
    if (attrNameStart == chars.$SQ || attrNameStart == chars.$DQ) {
      throw _createError(
          _unexpectedCharacterErrorMsg(attrNameStart), _cursor.getSpan());
    }
    _beginToken(TokenType.ATTR_NAME);
    bool Function(int code) nameEndPredicate;

    if (attrNameStart == chars.$LBRACKET) {
      var openBrackets = 0;

      // Be more permissive for which characters are allowed inside square-bracketed attributes,
      // because they usually end up being bound as attribute values. Some third-party packages
      // like Tailwind take advantage of this.
      nameEndPredicate = (int code) {
        if (code == chars.$LBRACKET) {
          openBrackets++;
        } else if (code == chars.$RBRACKET) {
          openBrackets--;
        }
        // Only check for name-ending characters if the brackets are balanced or mismatched.
        // Also interrupt the matching on new lines.
        return openBrackets <= 0 ? _isNameEnd(code) : chars.isNewLine(code);
      };
    } else {
      nameEndPredicate = _isNameEnd;
    }

    final prefixAndName = _consumePrefixAndName(nameEndPredicate);
    _endToken(prefixAndName);
  }

  void _consumeAttributeValue() {
    if (_cursor.peek() == chars.$SQ || _cursor.peek() == chars.$DQ) {
      final quoteChar = _cursor.peek();
      _consumeQuote(quoteChar);
      // In an attribute then end of the attribute value and the premature end to an interpolation
      // are both triggered by the `quoteChar`.
      bool endPredicate() => _cursor.peek() == quoteChar;
      _consumeWithInterpolation(
        TokenType.ATTR_VALUE_TEXT,
        TokenType.ATTR_VALUE_INTERPOLATION,
        endPredicate,
        endPredicate,
      );
      _consumeQuote(quoteChar);
    } else {
      bool endPredicate() => _isNameEnd(_cursor.peek());
      _consumeWithInterpolation(
        TokenType.ATTR_VALUE_TEXT,
        TokenType.ATTR_VALUE_INTERPOLATION,
        endPredicate,
        endPredicate,
      );
    }
  }

  void _consumeQuote(int quoteChar) {
    _beginToken(TokenType.ATTR_QUOTE);
    _requireCharCode(quoteChar);
    _endToken([String.fromCharCode(quoteChar)]);
  }

  void _consumeTagOpenEnd() {
    final tokenType = _attemptCharCode(chars.$SLASH)
        ? TokenType.TAG_OPEN_END_VOID
        : TokenType.TAG_OPEN_END;
    _beginToken(tokenType);
    _requireCharCode(chars.$GT);
    _endToken([]);
  }

  void _consumeTagClose(CharacterCursor start) {
    _beginToken(TokenType.TAG_CLOSE, start);
    _attemptCharCodeUntilFn(_isNotWhitespace);
    final prefixAndName = _consumePrefixAndName(_isNameEnd);
    _attemptCharCodeUntilFn(_isNotWhitespace);
    _requireCharCode(chars.$GT);
    _endToken(prefixAndName);
  }

  void _consumeExpansionFormStart() {
    _beginToken(TokenType.EXPANSION_FORM_START);
    _requireCharCode(chars.$LBRACE);
    _endToken([]);

    _expansionCaseStack.add(TokenType.EXPANSION_FORM_START);

    _beginToken(TokenType.RAW_TEXT);
    final condition = _readUntil(chars.$COMMA);
    final normalizedCondition = _processCarriageReturns(condition);
    if (_i18nNormalizeLineEndingsInICUs) {
      // We explicitly want to normalize line endings for this text.
      _endToken([normalizedCondition]);
    } else {
      // We are not normalizing line endings.
      final conditionToken = _endToken([condition]);
      if (normalizedCondition != condition) {
        nonNormalizedIcuExpressions.add(conditionToken);
      }
    }
    _requireCharCode(chars.$COMMA);
    _attemptCharCodeUntilFn(_isNotWhitespace);

    _beginToken(TokenType.RAW_TEXT);
    final type = _readUntil(chars.$COMMA);
    _endToken([type]);
    _requireCharCode(chars.$COMMA);
    _attemptCharCodeUntilFn(_isNotWhitespace);
  }

  void _consumeExpansionCaseStart() {
    _beginToken(TokenType.EXPANSION_CASE_VALUE);
    final value = _readUntil(chars.$LBRACE).trim();
    _endToken([value]);
    _attemptCharCodeUntilFn(_isNotWhitespace);

    _beginToken(TokenType.EXPANSION_CASE_EXP_START);
    _requireCharCode(chars.$LBRACE);
    _endToken([]);
    _attemptCharCodeUntilFn(_isNotWhitespace);

    _expansionCaseStack.add(TokenType.EXPANSION_CASE_EXP_START);
  }

  void _consumeExpansionCaseEnd() {
    _beginToken(TokenType.EXPANSION_CASE_EXP_END);
    _requireCharCode(chars.$RBRACE);
    _endToken([]);
    _attemptCharCodeUntilFn(_isNotWhitespace);

    _expansionCaseStack.removeLast();
  }

  void _consumeExpansionFormEnd() {
    _beginToken(TokenType.EXPANSION_FORM_END);
    _requireCharCode(chars.$RBRACE);
    _endToken([]);

    _expansionCaseStack.removeLast();
  }

  /// Consume a string that may contain interpolation expressions.
  ///
  /// The first token consumed will be of `tokenType` and then there will be alternating
  /// `interpolationTokenType` and `tokenType` tokens until the `endPredicate()` returns true.
  ///
  /// If an interpolation token ends prematurely it will have no end marker in its `parts` array.
  ///
  /// @param textTokenType the kind of tokens to interleave around interpolation tokens.
  /// @param interpolationTokenType the kind of tokens that contain interpolation.
  /// @param endPredicate a function that should return true when we should stop consuming.
  /// @param endInterpolation a function that should return true if there is a premature end to an
  ///     interpolation expression - i.e. before we get to the normal interpolation closing marker.
  void _consumeWithInterpolation(
    TokenType textTokenType,
    TokenType interpolationTokenType,
    bool Function() endPredicate,
    bool Function() endInterpolation,
  ) {
    _beginToken(textTokenType);
    final parts = <String>[];

    while (!endPredicate()) {
      final current = _cursor.clone();
      if (_attemptStr(_INTERPOLATION_START)) {
        _endToken([_processCarriageReturns(parts.join())], current);
        parts.clear();
        _consumeInterpolation(
            interpolationTokenType, current, endInterpolation);
        _beginToken(textTokenType);
      } else if (_cursor.peek() == chars.$AMPERSAND) {
        _endToken([_processCarriageReturns(parts.join())]);
        parts.clear();
        _consumeEntity(textTokenType);
        _beginToken(textTokenType);
      } else {
        parts.add(_readChar());
      }
    }

    // It is possible that an interpolation was started but not ended inside this text token.
    // Make sure that we reset the state of the lexer correctly.
    _inInterpolation = false;

    _endToken([_processCarriageReturns(parts.join())]);
  }

  /// Consume a block of text that has been interpreted as an Angular interpolation.
  ///
  /// @param interpolationTokenType the type of the interpolation token to generate.
  /// @param interpolationStart a cursor that points to the start of this interpolation.
  /// @param prematureEndPredicate a function that should return true if the next characters indicate
  ///     an end to the interpolation before its normal closing marker.
  void _consumeInterpolation(
    TokenType interpolationTokenType,
    CharacterCursor interpolationStart,
    bool Function()? prematureEndPredicate,
  ) {
    final parts = <String>[];
    _beginToken(interpolationTokenType, interpolationStart);
    parts.add(_INTERPOLATION_START);

    // Find the end of the interpolation, ignoring content inside quotes.
    final expressionStart = _cursor.clone();
    int? inQuote;
    var inComment = false;
    while (_cursor.peek() != chars.$EOF &&
        (prematureEndPredicate == null || !prematureEndPredicate())) {
      final current = _cursor.clone();

      if (_isTagStart()) {
        // We are starting what looks like an HTML element in the middle of this interpolation.
        // Reset the cursor to before the `<` character and end the interpolation token.
        // (This is actually wrong but here for backward compatibility).
        _cursor = current;
        parts.add(_getProcessedChars(expressionStart, current));
        _endToken(parts);
        return;
      }

      if (inQuote == null) {
        if (_attemptStr(_INTERPOLATION_END)) {
          // We are not in a string, and we hit the end interpolation marker
          parts.add(_getProcessedChars(expressionStart, current));
          parts.add(_INTERPOLATION_END);
          _endToken(parts);
          return;
        } else if (_attemptStr('//')) {
          // Once we are in a comment we ignore any quotes
          inComment = true;
        }
      }

      final char = _cursor.peek();
      _cursor.advance();
      if (char == chars.$BACKSLASH) {
        // Skip the next character because it was escaped.
        _cursor.advance();
      } else if (char == inQuote) {
        // Exiting the current quoted string
        inQuote = null;
      } else if (!inComment && inQuote == null && chars.isQuote(char)) {
        // Entering a new quoted string
        inQuote = char;
      }
    }

    // We hit EOF without finding a closing interpolation marker
    parts.add(_getProcessedChars(expressionStart, _cursor));
    _endToken(parts);
  }

  String _getProcessedChars(CharacterCursor start, CharacterCursor end) {
    return _processCarriageReturns(end.getChars(start));
  }

  bool _isTextEnd() {
    if (_isTagStart() || _cursor.peek() == chars.$EOF) {
      return true;
    }

    if (_tokenizeIcu && !_inInterpolation) {
      if (_isExpansionFormStart()) {
        // start of an expansion form
        return true;
      }

      if (_cursor.peek() == chars.$RBRACE && _isInExpansionCase()) {
        // end of and expansion case
        return true;
      }
    }

    if (_tokenizeBlocks &&
        !_inInterpolation &&
        !_isInExpansion() &&
        (_isBlockStart() || _isLetStart() || _cursor.peek() == chars.$RBRACE)) {
      return true;
    }

    return false;
  }

  /// Returns true if the current cursor is pointing to the start of a tag
  /// (opening/closing/comments/cdata/etc).
  bool _isTagStart() {
    if (_cursor.peek() == chars.$LT) {
      // We assume that `<` followed by whitespace is not the start of an HTML element.
      final tmp = _cursor.clone();
      tmp.advance();
      // If the next character is alphabetic, ! nor / then it is a tag start
      final code = tmp.peek();
      if ((chars.$a <= code && code <= chars.$z) ||
          (chars.$A <= code && code <= chars.$Z) ||
          code == chars.$SLASH ||
          code == chars.$BANG ||
          code == chars.$QUESTION) {
        return true;
      }
    }
    return false;
  }

  String _readUntil(int char) {
    final start = _cursor.clone();
    _attemptUntilChar(char);
    return _cursor.getChars(start);
  }

  bool _isInExpansion() {
    return _isInExpansionCase() || _isInExpansionForm();
  }

  bool _isInExpansionCase() {
    return _expansionCaseStack.isNotEmpty &&
        _expansionCaseStack.last == TokenType.EXPANSION_CASE_EXP_START;
  }

  bool _isInExpansionForm() {
    return _expansionCaseStack.isNotEmpty &&
        _expansionCaseStack.last == TokenType.EXPANSION_FORM_START;
  }

  bool _isExpansionFormStart() {
    if (_cursor.peek() != chars.$LBRACE) {
      return false;
    }
    final start = _cursor.clone();
    final isInterpolation = _attemptStr(_INTERPOLATION_START);
    _cursor = start;
    return !isInterpolation;
  }
}

bool _isNotWhitespace(int code) {
  return !chars.isWhitespace(code) || code == chars.$EOF;
}

bool _isNameEnd(int code) {
  return chars.isWhitespace(code) ||
      code == chars.$GT ||
      code == chars.$LT ||
      code == chars.$SLASH ||
      code == chars.$SQ ||
      code == chars.$DQ ||
      code == chars.$EQ ||
      code == chars.$EOF;
}

bool _isPrefixEnd(int code) {
  return (code < chars.$a || chars.$z < code) &&
      (code < chars.$A || chars.$Z < code) &&
      (code < chars.$0 || code > chars.$9);
}

bool _isDigitEntityEnd(int code) {
  return code == chars.$SEMICOLON ||
      code == chars.$EOF ||
      !chars.isAsciiHexDigit(code);
}

bool _isNamedEntityEnd(int code) {
  // Named entities may contain digits (e.g. &sup1;, &frac12;, &blk34;).
  return code == chars.$SEMICOLON ||
      code == chars.$EOF ||
      !(chars.isAsciiLetter(code) || chars.isDigit(code));
}

bool _isExpansionCaseStart(int peek) {
  return peek != chars.$RBRACE;
}

bool _compareCharCodeCaseInsensitive(int code1, int code2) {
  return _toUpperCaseCharCode(code1) == _toUpperCaseCharCode(code2);
}

int _toUpperCaseCharCode(int code) {
  return code >= chars.$a && code <= chars.$z
      ? code - chars.$a + chars.$A
      : code;
}

bool _isBlockNameChar(int code) {
  return chars.isAsciiLetter(code) || chars.isDigit(code) || code == chars.$_;
}

bool _isBlockParameterChar(int code) {
  return code != chars.$SEMICOLON && _isNotWhitespace(code);
}

bool _isAttributeTerminator(int code) {
  return code == chars.$SLASH ||
      code == chars.$GT ||
      code == chars.$LT ||
      code == chars.$EOF;
}

List<Token> _mergeTextTokens(List<Token> srcTokens) {
  final dstTokens = <Token>[];
  Token? lastDstToken;
  for (var i = 0; i < srcTokens.length; i++) {
    final token = srcTokens[i];
    if ((lastDstToken != null &&
            lastDstToken.type == TokenType.TEXT &&
            token.type == TokenType.TEXT) ||
        (lastDstToken != null &&
            lastDstToken.type == TokenType.ATTR_VALUE_TEXT &&
            token.type == TokenType.ATTR_VALUE_TEXT)) {
      lastDstToken.parts[0] += token.parts[0];
      // TS mutates `sourceSpan.end` in place; Dart spans are immutable.
      final span = lastDstToken.sourceSpan;
      lastDstToken.sourceSpan = ParseSourceSpan(
          span.start, token.sourceSpan.end, span.fullStart, span.details);
    } else {
      lastDstToken = token;
      dstTokens.add(lastDstToken);
    }
  }

  return dstTokens;
}

/// Emulates JavaScript's `parseInt(str, radix)` for non-negative values: parses
/// the longest valid prefix of digits (after leading whitespace) and returns
/// `null` (JS `NaN`) when there is none. Values that would not fit in a code
/// point are clamped to `0x110000` (i.e. "out of range").
int? _jsParseInt(String str, int radix) {
  var i = 0;
  while (i < str.length && chars.isWhitespace(str.codeUnitAt(i))) {
    i++;
  }
  var value = 0;
  var digits = 0;
  for (; i < str.length; i++) {
    final c = str.codeUnitAt(i);
    int d;
    if (c >= chars.$0 && c <= chars.$9) {
      d = c - chars.$0;
    } else if (c >= chars.$a && c <= chars.$z) {
      d = c - chars.$a + 10;
    } else if (c >= chars.$A && c <= chars.$Z) {
      d = c - chars.$A + 10;
    } else {
      break;
    }
    if (d >= radix) break;
    digits++;
    if (value <= 0x10FFFF) {
      value = value * radix + d;
      if (value > 0x10FFFF) value = 0x110000;
    }
  }
  return digits == 0 ? null : value;
}

/// The _Tokenizer uses objects of this type to move through the input text,
/// extracting "parsed characters". These could be more than one actual character
/// if the text contains escape sequences.
abstract class CharacterCursor {
  /// Initialize the cursor.
  void init();

  /// The parsed character at the current cursor position.
  int peek();

  /// Advance the cursor by one parsed character.
  void advance();

  /// Get a span from the marked start point to the current point.
  ParseSourceSpan getSpan(
      [CharacterCursor? start, List<int>? leadingTriviaCodePoints]);

  /// Get the parsed characters from the marked start point to the current point.
  String getChars(CharacterCursor start);

  /// The number of characters left before the end of the cursor.
  int charsLeft();

  /// The number of characters between `this` cursor and `other` cursor.
  int diff(CharacterCursor other);

  /// Make a copy of this cursor
  CharacterCursor clone();
}

class CursorState {
  CursorState(this.peek, this.offset, this.line, this.column);

  int peek;
  int offset;
  int line;
  int column;

  CursorState copy() => CursorState(peek, offset, line, column);
}

class PlainCharacterCursor implements CharacterCursor {
  PlainCharacterCursor(ParseSourceFile file, LexerRange range)
      : file = file,
        input = file.content,
        end = range.endPos,
        state =
            CursorState(-1, range.startPos, range.startLine, range.startCol);

  /// Copy constructor (the TS constructor overload taking a cursor).
  PlainCharacterCursor.copy(PlainCharacterCursor other)
      : file = other.file,
        input = other.input,
        end = other.end,
        // Note: avoid using `{...fileOrCursor.state}` here as that has a severe performance penalty.
        state = other.state.copy();

  CursorState state;
  final ParseSourceFile file;
  final String input;
  final int end;

  @override
  PlainCharacterCursor clone() {
    return PlainCharacterCursor.copy(this);
  }

  @override
  int peek() {
    return state.peek;
  }

  @override
  int charsLeft() {
    return end - state.offset;
  }

  @override
  int diff(covariant PlainCharacterCursor other) {
    return state.offset - other.state.offset;
  }

  @override
  void advance() {
    advanceState(state);
  }

  @override
  void init() {
    updatePeek(state);
  }

  @override
  ParseSourceSpan getSpan(
      [covariant PlainCharacterCursor? start,
      List<int>? leadingTriviaCodePoints]) {
    var s = start ?? this;
    final fullStart = s;
    if (leadingTriviaCodePoints != null) {
      while (diff(s) > 0 && leadingTriviaCodePoints.contains(s.peek())) {
        if (identical(fullStart, s)) {
          s = s.clone();
        }
        s.advance();
      }
    }
    start = s;
    final startLocation = _locationFromCursor(start);
    final endLocation = _locationFromCursor(this);
    final fullStartLocation = !identical(fullStart, start)
        ? _locationFromCursor(fullStart)
        : startLocation;
    return ParseSourceSpan(startLocation, endLocation, fullStartLocation);
  }

  @override
  String getChars(covariant PlainCharacterCursor start) {
    return input.substring(start.state.offset, state.offset);
  }

  int charAt(int pos) {
    return input.codeUnitAt(pos);
  }

  void advanceState(CursorState state) {
    if (state.offset >= end) {
      this.state = state;
      throw CursorError('Unexpected character "EOF"', this);
    }
    final currentChar = charAt(state.offset);
    if (currentChar == chars.$LF) {
      state.line++;
      state.column = 0;
    } else if (!chars.isNewLine(currentChar)) {
      state.column++;
    }
    state.offset++;
    updatePeek(state);
  }

  void updatePeek(CursorState state) {
    state.peek = state.offset >= end ? chars.$EOF : charAt(state.offset);
  }

  ParseLocation _locationFromCursor(PlainCharacterCursor cursor) {
    return ParseLocation(
      cursor.file,
      cursor.state.offset,
      cursor.state.line,
      cursor.state.column,
    );
  }
}

class EscapedCharacterCursor extends PlainCharacterCursor {
  EscapedCharacterCursor(super.file, super.range) {
    internalState = state;
  }

  /// Copy constructor (the TS constructor overload taking a cursor).
  EscapedCharacterCursor.copy(EscapedCharacterCursor other)
      : super.copy(other) {
    internalState = other.internalState.copy();
  }

  late CursorState internalState;

  @override
  void advance() {
    state = internalState;
    super.advance();
    processEscapeSequence();
  }

  @override
  void init() {
    super.init();
    processEscapeSequence();
  }

  @override
  EscapedCharacterCursor clone() {
    return EscapedCharacterCursor.copy(this);
  }

  @override
  String getChars(covariant EscapedCharacterCursor start) {
    final cursor = start.clone();
    final chars = StringBuffer();
    while (cursor.internalState.offset < internalState.offset) {
      chars.writeCharCode(cursor.peek());
      cursor.advance();
    }
    return chars.toString();
  }

  /// Process the escape sequence that starts at the current position in the text.
  ///
  /// This method is called to ensure that `peek` has the unescaped value of escape sequences.
  void processEscapeSequence() {
    int peek() => internalState.peek;

    if (peek() == chars.$BACKSLASH) {
      // We have hit an escape sequence so we need the internal state to become independent
      // of the external state.
      internalState = state.copy();

      // Move past the backslash
      advanceState(internalState);

      // First check for standard control char sequences
      if (peek() == chars.$n) {
        state.peek = chars.$LF;
      } else if (peek() == chars.$r) {
        state.peek = chars.$CR;
      } else if (peek() == chars.$v) {
        state.peek = chars.$VTAB;
      } else if (peek() == chars.$t) {
        state.peek = chars.$TAB;
      } else if (peek() == chars.$b) {
        state.peek = chars.$BSPACE;
      } else if (peek() == chars.$f) {
        state.peek = chars.$FF;
      }

      // Now consider more complex sequences
      else if (peek() == chars.$u) {
        // Unicode code-point sequence
        advanceState(internalState); // advance past the `u` char
        if (peek() == chars.$LBRACE) {
          // Variable length Unicode, e.g. `\x{123}`
          advanceState(internalState); // advance past the `{` char
          // Advance past the variable number of hex digits until we hit a `}` char
          final digitStart = clone();
          var length = 0;
          while (peek() != chars.$RBRACE) {
            advanceState(internalState);
            length++;
          }
          state.peek = decodeHexDigits(digitStart, length);
        } else {
          // Fixed length Unicode, e.g. `ሴ`
          final digitStart = clone();
          advanceState(internalState);
          advanceState(internalState);
          advanceState(internalState);
          state.peek = decodeHexDigits(digitStart, 4);
        }
      } else if (peek() == chars.$x) {
        // Hex char code, e.g. `\x2F`
        advanceState(internalState); // advance past the `x` char
        final digitStart = clone();
        advanceState(internalState);
        state.peek = decodeHexDigits(digitStart, 2);
      } else if (chars.isOctalDigit(peek())) {
        // Octal char code, e.g. `\012`,
        var octal = '';
        var length = 0;
        var previous = clone();
        while (chars.isOctalDigit(peek()) && length < 3) {
          previous = clone();
          octal += String.fromCharCode(peek());
          advanceState(internalState);
          length++;
        }
        state.peek = int.parse(octal, radix: 8);
        // Backup one char
        internalState = previous.internalState;
      } else if (chars.isNewLine(internalState.peek)) {
        // Line continuation `\` followed by a new line
        advanceState(internalState); // advance over the newline
        state = internalState;
      } else {
        // If none of the `if` blocks were executed then we just have an escaped normal character.
        // In that case we just, effectively, skip the backslash from the character.
        state.peek = internalState.peek;
      }
    }
  }

  int decodeHexDigits(EscapedCharacterCursor start, int length) {
    final hex = input.substring(start.internalState.offset,
        _min(start.internalState.offset + length, input.length));
    final charCode = _jsParseInt(hex, 16);
    if (charCode != null) {
      return charCode;
    } else {
      start.state = start.internalState;
      throw CursorError('Invalid hexadecimal escape sequence', start);
    }
  }
}

int _min(int a, int b) => a < b ? a : b;

class CursorError implements Exception {
  CursorError(this.msg, this.cursor);

  final String msg;
  final CharacterCursor cursor;

  @override
  String toString() => msg;
}
