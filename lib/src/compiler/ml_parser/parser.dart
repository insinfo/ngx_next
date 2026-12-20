// Ported from angular/packages/compiler/src/ml_parser/parser.ts

import '../parse_util.dart';
import 'ast.dart' as html;
import 'entities.dart';
import 'lexer.dart';
import 'tags.dart';
import 'tokens.dart';

class TreeError extends ParseError {
  TreeError(this.elementName, ParseSourceSpan span, String msg)
      : super(span, msg);

  static TreeError create(
      String? elementName, ParseSourceSpan span, String msg) {
    return TreeError(elementName, span, msg);
  }

  String? elementName;
}

class ParseTreeResult {
  ParseTreeResult(this.rootNodes, this.errors);

  List<html.Node> rootNodes;
  List<ParseError> errors;
}

class Parser {
  Parser(this.getTagDefinition);

  TagDefinition Function(String tagName) getTagDefinition;

  ParseTreeResult parse(String source, String url, [TokenizeOptions? options]) {
    final tokenizeResult = tokenize(
        source, url, getTagDefinition, options ?? const TokenizeOptions());
    final parser = _TreeBuilder(tokenizeResult.tokens, getTagDefinition);
    parser.build();
    return ParseTreeResult(
      parser.rootNodes,
      <ParseError>[...tokenizeResult.errors, ...parser.errors],
    );
  }
}

class _TreeBuilder {
  _TreeBuilder(this.tokens, this.tagDefinitionResolver) {
    _advance();
  }

  final List<Token> tokens;
  final TagDefinition Function(String tagName) tagDefinitionResolver;

  int _index = -1;
  // `_peek` will be initialized by the call to `_advance()` in the constructor.
  late Token _peek;
  final List<html.NodeContainer> _containerStack = [];

  final List<html.Node> rootNodes = [];
  List<TreeError> errors = [];

  void build() {
    while (_peek.type != TokenType.EOF) {
      if (_peek.type == TokenType.TAG_OPEN_START ||
          _peek.type == TokenType.INCOMPLETE_TAG_OPEN) {
        _consumeElementStartTag(_advance());
      } else if (_peek.type == TokenType.TAG_CLOSE) {
        _consumeElementEndTag(_advance());
      } else if (_peek.type == TokenType.CDATA_START) {
        _closeVoidElement();
        _consumeCdata(_advance());
      } else if (_peek.type == TokenType.COMMENT_START) {
        _closeVoidElement();
        _consumeComment(_advance());
      } else if (_peek.type == TokenType.TEXT ||
          _peek.type == TokenType.RAW_TEXT ||
          _peek.type == TokenType.ESCAPABLE_RAW_TEXT) {
        _closeVoidElement();
        _consumeText(_advance());
      } else if (_peek.type == TokenType.EXPANSION_FORM_START) {
        _consumeExpansion(_advance());
      } else if (_peek.type == TokenType.BLOCK_OPEN_START) {
        _closeVoidElement();
        _consumeBlockOpen(_advance());
      } else if (_peek.type == TokenType.BLOCK_CLOSE) {
        _closeVoidElement();
        _consumeBlockClose(_advance());
      } else if (_peek.type == TokenType.INCOMPLETE_BLOCK_OPEN) {
        _closeVoidElement();
        _consumeIncompleteBlock(_advance());
      } else if (_peek.type == TokenType.LET_START) {
        _closeVoidElement();
        _consumeLet(_advance());
      } else if (_peek.type == TokenType.INCOMPLETE_LET) {
        _closeVoidElement();
        _consumeIncompleteLet(_advance());
      } else {
        // Skip all other tokens...
        _advance();
      }
    }

    for (final leftoverContainer in _containerStack) {
      // Unlike HTML elements, blocks aren't closed implicitly by the end of the file.
      if (leftoverContainer is html.Block) {
        errors.add(
          TreeError.create(
            leftoverContainer.name,
            leftoverContainer.sourceSpan,
            'Unclosed block "${leftoverContainer.name}"',
          ),
        );
      }
    }
  }

  Token _advance() {
    // The very first call (from the constructor) has no previous token.
    final prev = _index >= 0 ? _peek : null;
    if (_index < tokens.length - 1) {
      // Note: there is always an EOF token at the end
      _index++;
    }
    _peek = tokens[_index];
    return prev ?? _peek;
  }

  Token? _advanceIf(TokenType type) {
    if (_peek.type == type) {
      return _advance();
    }
    return null;
  }

  void _consumeCdata(CdataStartToken startToken) {
    // The lexer has reported an unterminated section, which has no text.
    // (Angular throws there.)
    final text = _advanceIf(TokenType.RAW_TEXT);
    if (text != null) _consumeText(text);
    _advanceIf(TokenType.CDATA_END);
  }

  void _consumeComment(CommentStartToken token) {
    final text = _advanceIf(TokenType.RAW_TEXT);
    final endToken = _advanceIf(TokenType.COMMENT_END);
    final value = text != null ? text.parts[0].trim() : null;
    final sourceSpan = endToken == null
        ? token.sourceSpan
        : ParseSourceSpan(
            token.sourceSpan.start,
            endToken.sourceSpan.end,
            token.sourceSpan.fullStart,
          );
    _addToParent(html.Comment(value, sourceSpan));
  }

  void _consumeExpansion(ExpansionFormStartToken token) {
    final switchValue = _advance();

    final type = _advance();
    final cases = <html.ExpansionCase>[];

    // read =
    while (_peek.type == TokenType.EXPANSION_CASE_VALUE) {
      final expCase = _parseExpansionCase();
      if (expCase == null) return; // error
      cases.add(expCase);
    }

    // read the final }
    if (_peek.type != TokenType.EXPANSION_FORM_END) {
      errors.add(
        TreeError.create(
            null, _peek.sourceSpan, "Invalid ICU message. Missing '}'."),
      );
      return;
    }
    final sourceSpan = ParseSourceSpan(
      token.sourceSpan.start,
      _peek.sourceSpan.end,
      token.sourceSpan.fullStart,
    );
    _addToParent(
      html.Expansion(
        switchValue.parts[0],
        type.parts[0],
        cases,
        sourceSpan,
        switchValue.sourceSpan,
      ),
    );

    _advance();
  }

  html.ExpansionCase? _parseExpansionCase() {
    final value = _advance();

    // read {
    if (_peek.type != TokenType.EXPANSION_CASE_EXP_START) {
      errors.add(
        TreeError.create(
            null, _peek.sourceSpan, "Invalid ICU message. Missing '{'."),
      );
      return null;
    }

    // read until }
    final start = _advance();

    final exp = _collectExpansionExpTokens(start);
    if (exp == null) return null;

    final end = _advance();
    exp.add(Token(TokenType.EOF, [], end.sourceSpan));

    // parse everything in between { and }
    final expansionCaseParser = _TreeBuilder(exp, tagDefinitionResolver);
    expansionCaseParser.build();
    if (expansionCaseParser.errors.isNotEmpty) {
      errors = [...errors, ...expansionCaseParser.errors];
      return null;
    }

    final sourceSpan = ParseSourceSpan(
      value.sourceSpan.start,
      end.sourceSpan.end,
      value.sourceSpan.fullStart,
    );
    final expSourceSpan = ParseSourceSpan(
      start.sourceSpan.start,
      end.sourceSpan.end,
      start.sourceSpan.fullStart,
    );
    return html.ExpansionCase(
      value.parts[0],
      expansionCaseParser.rootNodes,
      sourceSpan,
      value.sourceSpan,
      expSourceSpan,
    );
  }

  List<Token>? _collectExpansionExpTokens(Token start) {
    final exp = <Token>[];
    final expansionFormStack = <TokenType>[TokenType.EXPANSION_CASE_EXP_START];

    while (true) {
      if (_peek.type == TokenType.EXPANSION_FORM_START ||
          _peek.type == TokenType.EXPANSION_CASE_EXP_START) {
        expansionFormStack.add(_peek.type);
      }

      if (_peek.type == TokenType.EXPANSION_CASE_EXP_END) {
        if (_lastOnStack(
            expansionFormStack, TokenType.EXPANSION_CASE_EXP_START)) {
          expansionFormStack.removeLast();
          if (expansionFormStack.isEmpty) return exp;
        } else {
          errors.add(
            TreeError.create(
                null, start.sourceSpan, "Invalid ICU message. Missing '}'."),
          );
          return null;
        }
      }

      if (_peek.type == TokenType.EXPANSION_FORM_END) {
        if (_lastOnStack(expansionFormStack, TokenType.EXPANSION_FORM_START)) {
          expansionFormStack.removeLast();
        } else {
          errors.add(
            TreeError.create(
                null, start.sourceSpan, "Invalid ICU message. Missing '}'."),
          );
          return null;
        }
      }

      if (_peek.type == TokenType.EOF) {
        errors.add(
          TreeError.create(
              null, start.sourceSpan, "Invalid ICU message. Missing '}'."),
        );
        return null;
      }

      exp.add(_advance());
    }
  }

  void _consumeText(InterpolatedTextToken token) {
    final tokens = <InterpolatedTextToken>[token];
    final startSpan = token.sourceSpan;
    var text = token.parts[0];
    if (text.isNotEmpty && text[0] == '\n') {
      final parent = _getContainer();

      if (parent != null &&
          parent.children.isEmpty &&
          (_getTagDefinition(parent)?.ignoreFirstLf ?? false)) {
        text = text.substring(1);
        tokens[0] = Token(token.type, [text], token.sourceSpan);
      }
    }

    while (_peek.type == TokenType.INTERPOLATION ||
        _peek.type == TokenType.TEXT ||
        _peek.type == TokenType.ENCODED_ENTITY) {
      token = _advance();
      tokens.add(token);
      if (token.type == TokenType.INTERPOLATION) {
        // For backward compatibility we decode HTML entities that appear in interpolation
        // expressions. This is arguably a bug, but it could be a considerable breaking change to
        // fix it. It should be addressed in a larger project to refactor the entire parser/lexer
        // chain after View Engine has been removed.
        text +=
            token.parts.join().replaceAllMapped(_ENTITY_REGEXP, _decodeEntity);
      } else if (token.type == TokenType.ENCODED_ENTITY) {
        text += token.parts[0];
      } else {
        text += token.parts.join();
      }
    }

    if (text.isNotEmpty) {
      final endSpan = token.sourceSpan;
      _addToParent(
        html.Text(
          text,
          ParseSourceSpan(startSpan.start, endSpan.end, startSpan.fullStart,
              startSpan.details),
          tokens,
        ),
      );
    }
  }

  void _closeVoidElement() {
    final el = _getContainer();
    if (el != null && (_getTagDefinition(el)?.isVoid ?? false)) {
      _containerStack.removeLast();
    }
  }

  void _consumeElementStartTag(Token startTagToken) {
    final attrs = <html.Attribute>[];
    final comments = <html.StartTagComment>[];
    _consumeAttributes(attrs, comments);

    final fullName =
        _getElementFullName(startTagToken, _getClosestElementLikeParent());
    final tagDef = _getTagDefinition(fullName);
    var selfClosing = false;
    // Note: There could have been a tokenizer error
    // so that we don't get a token for the end tag...
    if (_peek.type == TokenType.TAG_OPEN_END_VOID) {
      _advance();
      selfClosing = true;
      if (!((tagDef?.canSelfClose ?? false) ||
          getNsPrefix(fullName) != null ||
          (tagDef?.isVoid ?? false))) {
        errors.add(
          TreeError.create(
            fullName,
            startTagToken.sourceSpan,
            'Only void, custom and foreign elements can be self closed "${startTagToken.parts[1]}"',
          ),
        );
      }
    } else if (_peek.type == TokenType.TAG_OPEN_END) {
      _advance();
      selfClosing = false;
    }
    final end = _peek.sourceSpan.fullStart;
    final span = ParseSourceSpan(
      startTagToken.sourceSpan.start,
      end,
      startTagToken.sourceSpan.fullStart,
    );
    // Create a separate `startSpan` because `span` will be modified when there is an `end` span.
    final startSpan = ParseSourceSpan(
      startTagToken.sourceSpan.start,
      end,
      startTagToken.sourceSpan.fullStart,
    );
    final el = html.Element(
      fullName,
      attrs,
      [],
      selfClosing,
      span,
      startSpan,
      null,
      tagDef?.isVoid ?? false,
      null,
      comments,
    );
    final parent = _getContainer();
    final isClosedByChild = parent != null &&
        (_getTagDefinition(parent)?.isClosedByChild(el.name) ?? false);
    _pushContainer(el, isClosedByChild);

    if (selfClosing) {
      // Elements that are self-closed have their `endSourceSpan` set to the full span, as the
      // element start tag also represents the end tag.
      _popContainer<html.Element>(fullName, span);
    } else if (startTagToken.type == TokenType.INCOMPLETE_TAG_OPEN) {
      // We already know the opening tag is not complete, so it is unlikely it has a corresponding
      // close tag. Let's optimistically parse it as a full element and emit an error.
      _popContainer<html.Element>(fullName, null);
      errors.add(
        TreeError.create(
            fullName, span, 'Opening tag "$fullName" not terminated.'),
      );
    }
  }

  void _consumeAttributes(
    List<html.Attribute> attributesResult,
    List<html.StartTagComment> commentsResult,
  ) {
    while (_peek.type == TokenType.ATTR_NAME ||
        _peek.type == TokenType.IN_ELEMENT_COMMENT) {
      if (_peek.type == TokenType.ATTR_NAME) {
        attributesResult.add(_consumeAttr(_advance()));
      } else {
        final commentToken = _advance();
        commentsResult.add(
          html.StartTagComment(
            commentToken.parts[0],
            commentToken.parts[1],
            commentToken.sourceSpan,
          ),
        );
      }
    }
  }

  /// [nodeOrName] is either an [html.Node] or a tag name [String].
  TagDefinition? _getTagDefinition(Object nodeOrName) {
    if (nodeOrName is String) {
      return tagDefinitionResolver(nodeOrName);
    } else if (nodeOrName is html.Element) {
      return tagDefinitionResolver(nodeOrName.name);
    } else {
      return null;
    }
  }

  void _pushContainer(html.NodeContainer node, bool isClosedByChild) {
    if (isClosedByChild) {
      _containerStack.removeLast();
    }

    _addToParent(node);
    _containerStack.add(node);
  }

  void _consumeElementEndTag(TagCloseToken endTagToken) {
    final fullName =
        _getElementFullName(endTagToken, _getClosestElementLikeParent());

    if (_getTagDefinition(fullName)?.isVoid ?? false) {
      errors.add(
        TreeError.create(
          fullName,
          endTagToken.sourceSpan,
          'Void elements do not have end tags "${endTagToken.parts[1]}"',
        ),
      );
    } else if (!_popContainer<html.Element>(fullName, endTagToken.sourceSpan)) {
      final errMsg =
          'Unexpected closing tag "$fullName". It may happen when the tag has already been closed by another tag. For more info see https://www.w3.org/TR/html5/syntax.html#closing-elements-that-have-implied-end-tags';
      errors.add(TreeError.create(fullName, endTagToken.sourceSpan, errMsg));
    }
  }

  /// Closes the nearest element with the tag name `fullName` in the parse tree.
  /// `endSourceSpan` is the span of the closing tag, or null if the element does
  /// not have a closing tag (for example, this happens when an incomplete
  /// opening tag is recovered).
  ///
  /// (TS passes the expected node constructor as `expectedType`; in Dart it is
  /// the type argument [T].)
  bool _popContainer<T extends html.NodeContainer>(
    String? expectedName,
    ParseSourceSpan? endSourceSpan,
  ) {
    var unexpectedCloseTagDetected = false;
    for (var stackIndex = _containerStack.length - 1;
        stackIndex >= 0;
        stackIndex--) {
      final node = _containerStack[stackIndex];
      final nodeName = node.name;

      if ((nodeName == expectedName || expectedName == null) && node is T) {
        // Record the parse span with the element that is being closed. Any elements that are
        // removed from the element stack at this point are closed implicitly, so they won't get
        // an end source span (as there is no explicit closing element).
        node.endSourceSpan = endSourceSpan;
        if (endSourceSpan != null) {
          // TS: `node.sourceSpan.end = endSourceSpan.end` (in-place mutation).
          final span = node.sourceSpan;
          node.sourceSpan = ParseSourceSpan(
              span.start, endSourceSpan.end, span.fullStart, span.details);
        }
        _containerStack.removeRange(stackIndex, _containerStack.length);
        return !unexpectedCloseTagDetected;
      }

      // Blocks and most elements are not self closing.
      if (node is html.Block ||
          !(_getTagDefinition(node)?.closedByParent ?? false)) {
        // Note that we encountered an unexpected close tag but continue processing the element
        // stack so we can assign an `endSourceSpan` if there is a corresponding start tag for this
        // end tag in the stack.
        unexpectedCloseTagDetected = true;
      }
    }
    return false;
  }

  html.Attribute _consumeAttr(AttributeNameToken attrName) {
    final fullName = mergeNsAndName(attrName.parts[0], attrName.parts[1]);
    if (attrName.parts[0].isEmpty && attrName.parts[1].startsWith(':')) {
      errors.add(
        TreeError.create(
          attrName.parts[1],
          attrName.sourceSpan,
          "Invalid attribute name '${attrName.parts[1]}'. Attribute names cannot start with a colon.",
        ),
      );
    }
    var attrEnd = attrName.sourceSpan.end;

    // Consume any quote
    if (_peek.type == TokenType.ATTR_QUOTE) {
      _advance();
    }

    // Consume the attribute value
    var value = '';
    final valueTokens = <InterpolatedAttributeToken>[];
    ParseSourceSpan? valueStartSpan;
    ParseLocation? valueEnd;
    final nextTokenType = _peek.type;
    if (nextTokenType == TokenType.ATTR_VALUE_TEXT) {
      valueStartSpan = _peek.sourceSpan;
      valueEnd = _peek.sourceSpan.end;
      while (_peek.type == TokenType.ATTR_VALUE_TEXT ||
          _peek.type == TokenType.ATTR_VALUE_INTERPOLATION ||
          _peek.type == TokenType.ENCODED_ENTITY) {
        final valueToken = _advance();
        valueTokens.add(valueToken);
        if (valueToken.type == TokenType.ATTR_VALUE_INTERPOLATION) {
          // For backward compatibility we decode HTML entities that appear in interpolation
          // expressions. This is arguably a bug, but it could be a considerable breaking change to
          // fix it. It should be addressed in a larger project to refactor the entire parser/lexer
          // chain after View Engine has been removed.
          value += valueToken.parts
              .join()
              .replaceAllMapped(_ENTITY_REGEXP, _decodeEntity);
        } else if (valueToken.type == TokenType.ENCODED_ENTITY) {
          value += valueToken.parts[0];
        } else {
          value += valueToken.parts.join();
        }
        valueEnd = attrEnd = valueToken.sourceSpan.end;
      }
    }

    // Consume any quote
    if (_peek.type == TokenType.ATTR_QUOTE) {
      final quoteToken = _advance();
      attrEnd = quoteToken.sourceSpan.end;
    }

    final valueSpan = valueStartSpan != null && valueEnd != null
        ? ParseSourceSpan(
            valueStartSpan.start, valueEnd, valueStartSpan.fullStart)
        : null;
    return html.Attribute(
      fullName,
      value,
      ParseSourceSpan(
          attrName.sourceSpan.start, attrEnd, attrName.sourceSpan.fullStart),
      attrName.sourceSpan,
      valueSpan,
      valueTokens.isNotEmpty ? valueTokens : null,
      null,
    );
  }

  void _consumeBlockOpen(BlockOpenStartToken token) {
    final parameters = <html.BlockParameter>[];

    while (_peek.type == TokenType.BLOCK_PARAMETER) {
      final paramToken = _advance();
      parameters
          .add(html.BlockParameter(paramToken.parts[0], paramToken.sourceSpan));
    }

    if (_peek.type == TokenType.BLOCK_OPEN_END) {
      _advance();
    }

    final end = _peek.sourceSpan.fullStart;
    final span = ParseSourceSpan(
        token.sourceSpan.start, end, token.sourceSpan.fullStart);
    // Create a separate `startSpan` because `span` will be modified when there is an `end` span.
    final startSpan = ParseSourceSpan(
        token.sourceSpan.start, end, token.sourceSpan.fullStart);
    final block = html.Block(
        token.parts[0], parameters, [], span, token.sourceSpan, startSpan);
    _pushContainer(block, false);
  }

  void _consumeBlockClose(BlockCloseToken token) {
    final initialStackLength = _containerStack.length;
    final topNode =
        initialStackLength > 0 ? _containerStack[initialStackLength - 1] : null;
    if (!_popContainer<html.Block>(null, token.sourceSpan)) {
      if (_containerStack.length < initialStackLength) {
        final nodeName = topNode!.name;
        errors.add(
          TreeError.create(
            null,
            token.sourceSpan,
            'Unexpected closing block. The block may have been closed earlier. '
            'Did you forget to close the <$nodeName> element? '
            'If you meant to write the `}` character, you should use the "&#125;" '
            'HTML entity instead.',
          ),
        );
        return;
      }

      errors.add(
        TreeError.create(
          null,
          token.sourceSpan,
          'Unexpected closing block. The block may have been closed earlier. '
          'If you meant to write the `}` character, you should use the "&#125;" '
          'HTML entity instead.',
        ),
      );
    }
  }

  void _consumeIncompleteBlock(IncompleteBlockOpenToken token) {
    final parameters = <html.BlockParameter>[];

    while (_peek.type == TokenType.BLOCK_PARAMETER) {
      final paramToken = _advance();
      parameters
          .add(html.BlockParameter(paramToken.parts[0], paramToken.sourceSpan));
    }

    final end = _peek.sourceSpan.fullStart;
    final span = ParseSourceSpan(
        token.sourceSpan.start, end, token.sourceSpan.fullStart);
    // Create a separate `startSpan` because `span` will be modified when there is an `end` span.
    final startSpan = ParseSourceSpan(
        token.sourceSpan.start, end, token.sourceSpan.fullStart);
    final block = html.Block(
        token.parts[0], parameters, [], span, token.sourceSpan, startSpan);
    _pushContainer(block, false);

    // Incomplete blocks don't have children so we close them immediately and report an error.
    _popContainer<html.Block>(null, null);

    errors.add(
      TreeError.create(
        token.parts[0],
        span,
        'Incomplete block "${token.parts[0]}". If you meant to write the @ character, '
        'you should use the "&#64;" HTML entity instead.',
      ),
    );
  }

  void _consumeLet(LetStartToken startToken) {
    final name = startToken.parts[0];
    LetValueToken valueToken;
    LetEndToken endToken;

    if (name.isEmpty) {
      // Angular accepts it, declaring a variable that cannot be read.
      errors.add(TreeError.create(
          name, startToken.sourceSpan, 'Invalid @let declaration. Declaration must have a name.'));
      _advanceIf(TokenType.LET_VALUE);
      _advanceIf(TokenType.LET_END);
      return;
    }
    if (_peek.type != TokenType.LET_VALUE) {
      errors.add(
        TreeError.create(
          startToken.parts[0],
          startToken.sourceSpan,
          'Invalid @let declaration "$name". Declaration must have a value.',
        ),
      );
      return;
    } else {
      valueToken = _advance();
    }

    if (_peek.type != TokenType.LET_END) {
      errors.add(
        TreeError.create(
          startToken.parts[0],
          startToken.sourceSpan,
          'Unterminated @let declaration "$name". Declaration must be terminated with a semicolon.',
        ),
      );
      return;
    } else {
      endToken = _advance();
    }

    final end = endToken.sourceSpan.end;
    final span = ParseSourceSpan(
      startToken.sourceSpan.start,
      end,
      startToken.sourceSpan.fullStart,
    );

    // The start token usually captures the `@let`. Construct a name span by
    // offsetting the start by the length of any text before the name.
    final startOffset = startToken.sourceSpan.toString().lastIndexOf(name);
    final nameStart = startToken.sourceSpan.start.moveBy(startOffset);
    final nameSpan = ParseSourceSpan(nameStart, startToken.sourceSpan.end);
    final node = html.LetDeclaration(
      name,
      valueToken.parts[0],
      span,
      nameSpan,
      valueToken.sourceSpan,
    );

    _addToParent(node);
  }

  void _consumeIncompleteLet(IncompleteLetToken token) {
    // Incomplete `@let` declaration may end up with an empty name.
    final name = token.parts.isNotEmpty ? token.parts[0] : '';
    final nameString = name.isNotEmpty ? ' "$name"' : '';

    // If there's at least a name, we can salvage an AST node that can be used for completions.
    if (name.isNotEmpty) {
      final startOffset = token.sourceSpan.toString().lastIndexOf(name);
      final nameStart = token.sourceSpan.start.moveBy(startOffset);
      final nameSpan = ParseSourceSpan(nameStart, token.sourceSpan.end);
      final valueSpan = ParseSourceSpan(
        token.sourceSpan.start,
        token.sourceSpan.start.moveBy(0),
      );
      final node =
          html.LetDeclaration(name, '', token.sourceSpan, nameSpan, valueSpan);
      _addToParent(node);
    }

    errors.add(
      TreeError.create(
        token.parts.isNotEmpty ? token.parts[0] : null,
        token.sourceSpan,
        'Incomplete @let declaration$nameString. '
        '@let declarations must be written as `@let <name> = <value>;`',
      ),
    );
  }

  html.NodeContainer? _getContainer() {
    return _containerStack.isNotEmpty ? _containerStack.last : null;
  }

  html.Element? _getClosestElementLikeParent() {
    for (var i = _containerStack.length - 1; i > -1; i--) {
      final current = _containerStack[i];
      if (current is html.Element) {
        return current;
      }
    }

    return null;
  }

  void _addToParent(html.Node node) {
    final parent = _getContainer();

    if (parent == null) {
      rootNodes.add(node);
    } else {
      parent.children.add(node);
    }
  }

  String _getElementFullName(
    Token token, // TagOpenStartToken | IncompleteTagOpenToken | TagCloseToken
    html.Element? parent,
  ) {
    final prefix = _getPrefix(token, parent);
    return mergeNsAndName(prefix, token.parts[1]);
  }

  String? _getPrefix(
    Token token, // TagOpenStartToken | IncompleteTagOpenToken | TagCloseToken
    html.Element? parent,
  ) {
    final tagName = token.parts[1];
    // TS: `token.parts[0] || this._getTagDefinition(tagName)?.implicitNamespacePrefix || ''`
    String? prefix = token.parts[0];
    if (prefix.isEmpty) {
      prefix = _getTagDefinition(tagName)?.implicitNamespacePrefix;
    }
    if (prefix == null || prefix.isEmpty) {
      prefix = '';
    }

    if (prefix.isEmpty && parent != null) {
      final parentName = parent.name;
      final parentTagName = splitNsName(parentName).$2;
      final parentTagDefinition = _getTagDefinition(parentTagName);
      if (parentTagDefinition != null &&
          !parentTagDefinition.preventNamespaceInheritance) {
        return getNsPrefix(parentName);
      }
    }

    return prefix;
  }
}

bool _lastOnStack(List<Object?> stack, Object? element) {
  return stack.isNotEmpty && stack[stack.length - 1] == element;
}

final RegExp _ENTITY_REGEXP = RegExp(r'&([^;]+);');
final RegExp _HEX_ENTITY_REGEXP =
    RegExp(r'^#x[a-f0-9]+$', caseSensitive: false);
final RegExp _DEC_ENTITY_REGEXP = RegExp(r'^#\d+$');

/// Decode the `entity` string, which we believe is the contents of an HTML entity.
///
/// If the string is not actually a valid/known entity then just return the original `match` string.
String _decodeEntity(Match m) {
  final match = m[0]!;
  final entity = m[1]!;
  final resolved = NAMED_ENTITIES[entity];
  if (resolved != null && resolved.isNotEmpty) {
    return resolved;
  }
  if (_HEX_ENTITY_REGEXP.hasMatch(entity)) {
    return String.fromCharCode(int.parse(entity.substring(2), radix: 16));
  }
  if (_DEC_ENTITY_REGEXP.hasMatch(entity)) {
    return String.fromCharCode(int.parse(entity.substring(1)));
  }
  return match;
}
