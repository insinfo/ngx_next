// Ported from angular/packages/compiler/src/ml_parser/html_whitespaces.ts
// ignore_for_file: constant_identifier_names

import 'ast.dart' as html;
import 'entities.dart';
import 'parser.dart';
import 'tokens.dart';

const String PRESERVE_WS_ATTR_NAME = 'ngPreserveWhitespaces';

const Set<String> _SKIP_WS_TRIM_TAGS = {
  'pre',
  'template',
  'textarea',
  'script',
  'style'
};

// Equivalent to \s with   (non-breaking space) excluded.
// Based on https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/RegExp
const String _WS_CHARS = ' \f\n\r\t\v ᠎ -     　﻿';
final RegExp _NO_WS_REGEXP = RegExp('[^$_WS_CHARS]');
final RegExp _WS_REPLACE_REGEXP = RegExp('[$_WS_CHARS]{2,}');

bool _hasPreserveWhitespacesAttr(List<html.Attribute> attrs) {
  return attrs.any((html.Attribute attr) => attr.name == PRESERVE_WS_ATTR_NAME);
}

/// &ngsp; is a placeholder for non-removable space
/// &ngsp; is converted to the 0xE500 PUA (Private Use Areas) unicode character
/// and later on replaced by a space.
String replaceNgsp(String value) {
  // lexer is replacing the &ngsp; pseudo-entity with NGSP_UNICODE
  return value.replaceAll(NGSP_UNICODE, ' ');
}

/// This visitor can walk HTML parse tree and remove / trim text nodes using the following rules:
/// - consider spaces, tabs and new lines as whitespace characters;
/// - drop text nodes consisting of whitespace characters only;
/// - for all other text nodes replace consecutive whitespace characters with one space;
/// - convert &ngsp; pseudo-entity to a single space;
///
/// Removal and trimming of whitespaces have positive performance impact (less code to generate
/// while compiling templates, faster view creation). At the same time it can be "destructive"
/// in some cases (whitespaces can influence layout). Because of the potential of breaking layout
/// this visitor is not activated by default in Angular 5 and people need to explicitly opt-in for
/// whitespace removal. The default option for whitespace removal will be revisited in Angular 6
/// and might be changed to "on" by default.
///
/// If `originalNodeMap` is provided, the transformed nodes will be mapped back to their original
/// inputs. Any output nodes not in the map were not transformed. This supports correlating and
/// porting information between the trimmed nodes and original nodes (such as `i18n` properties)
/// such that trimming whitespace does not does not drop required information from the node.
class WhitespaceVisitor extends html.Visitor {
  WhitespaceVisitor(
    this._preserveSignificantWhitespace, [
    this._originalNodeMap,
    this._requireContext = true,
  ]);

  final bool _preserveSignificantWhitespace;
  final Map<html.Node, html.Node>? _originalNodeMap;
  final bool _requireContext;

  // How many ICU expansions which are currently being visited. ICUs can be nested, so this
  // tracks the current depth of nesting. If this depth is greater than 0, then this visitor is
  // currently processing content inside an ICU expansion.
  int _icuExpansionDepth = 0;

  @override
  Object? visitElement(html.Element element, Object? context) {
    if (_SKIP_WS_TRIM_TAGS.contains(element.name) ||
        _hasPreserveWhitespacesAttr(element.attrs)) {
      // don't descent into elements where we need to preserve whitespaces
      // but still visit all attributes to eliminate one used as a market to preserve WS
      final newElement = html.Element(
        element.name,
        visitAllWithSiblings(this, element.attrs)
            .cast<html.Attribute>()
            .toList(),
        element.children,
        element.isSelfClosing,
        element.sourceSpan,
        element.startSourceSpan,
        element.endSourceSpan,
        element.isVoid,
        element.i18n,
        element.comments,
      );
      _originalNodeMap?[newElement] = element;
      return newElement;
    }

    final newElement = html.Element(
      element.name,
      element.attrs,
      visitAllWithSiblings(this, element.children).cast<html.Node>().toList(),
      element.isSelfClosing,
      element.sourceSpan,
      element.startSourceSpan,
      element.endSourceSpan,
      element.isVoid,
      element.i18n,
      element.comments,
    );
    _originalNodeMap?[newElement] = element;
    return newElement;
  }

  @override
  Object? visitAttribute(html.Attribute attribute, Object? context) {
    return attribute.name != PRESERVE_WS_ATTR_NAME ? attribute : null;
  }

  @override
  Object? visitText(html.Text text, Object? context) {
    final ctx = context as SiblingVisitorContext?;
    final isNotBlank = _NO_WS_REGEXP.hasMatch(text.value);
    final hasExpansionSibling = ctx != null &&
        (ctx.prev is html.Expansion || ctx.next is html.Expansion);

    // Do not trim whitespace within ICU expansions when preserving significant whitespace.
    // Historically, ICU whitespace was never trimmed and this is really a bug. However fixing it
    // would change message IDs which we can't easily do. Instead we only trim ICU whitespace within
    // ICU expansions when not preserving significant whitespace, which is the new behavior where it
    // most matters.
    final inIcuExpansion = _icuExpansionDepth > 0;
    if (inIcuExpansion && _preserveSignificantWhitespace) return text;

    if (isNotBlank || hasExpansionSibling) {
      // Process the whitespace in the tokens of this Text node
      final tokens = text.tokens
          .map((token) => token.type == TokenType.TEXT
              ? _createWhitespaceProcessedTextToken(token)
              : token)
          .toList();

      // Fully trim message when significant whitespace is not preserved.
      if (!_preserveSignificantWhitespace && tokens.isNotEmpty) {
        // The first token should only call `.trimStart()` and the last token
        // should only call `.trimEnd()`, but there might be only one token which
        // needs to call both.
        final firstToken = tokens[0];
        tokens[0] = _trimLeadingWhitespace(firstToken, ctx);

        final lastToken =
            tokens[tokens.length - 1]; // Could be the same as the first token.
        tokens[tokens.length - 1] = _trimTrailingWhitespace(lastToken, ctx);
      }

      // Process the whitespace of the value of this Text node. Also trim the leading/trailing
      // whitespace when we don't need to preserve significant whitespace.
      final processed = _processWhitespace(text.value);
      final value = _preserveSignificantWhitespace
          ? processed
          : _trimLeadingAndTrailingWhitespace(processed, ctx);
      final result = html.Text(value, text.sourceSpan, tokens, text.i18n);
      _originalNodeMap?[result] = text;
      return result;
    }

    return null;
  }

  @override
  Object? visitComment(html.Comment comment, Object? context) {
    return comment;
  }

  @override
  Object? visitExpansion(html.Expansion expansion, Object? context) {
    _icuExpansionDepth++;
    html.Expansion newExpansion;
    try {
      newExpansion = html.Expansion(
        expansion.switchValue,
        expansion.type,
        visitAllWithSiblings(this, expansion.cases)
            .cast<html.ExpansionCase>()
            .toList(),
        expansion.sourceSpan,
        expansion.switchValueSourceSpan,
        expansion.i18n,
      );
    } finally {
      _icuExpansionDepth--;
    }

    _originalNodeMap?[newExpansion] = expansion;

    return newExpansion;
  }

  @override
  Object? visitExpansionCase(
      html.ExpansionCase expansionCase, Object? context) {
    final newExpansionCase = html.ExpansionCase(
      expansionCase.value,
      visitAllWithSiblings(this, expansionCase.expression)
          .cast<html.Node>()
          .toList(),
      expansionCase.sourceSpan,
      expansionCase.valueSourceSpan,
      expansionCase.expSourceSpan,
    );
    _originalNodeMap?[newExpansionCase] = expansionCase;
    return newExpansionCase;
  }

  @override
  Object? visitBlock(html.Block block, Object? context) {
    final newBlock = html.Block(
      block.name,
      block.parameters,
      visitAllWithSiblings(this, block.children).cast<html.Node>().toList(),
      block.sourceSpan,
      block.nameSpan,
      block.startSourceSpan,
      block.endSourceSpan,
    );
    _originalNodeMap?[newBlock] = block;
    return newBlock;
  }

  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) {
    return parameter;
  }

  @override
  Object? visitLetDeclaration(html.LetDeclaration decl, Object? context) {
    return decl;
  }

  @override
  Object? visit(html.Node node, Object? context) {
    // `visitAllWithSiblings` provides context necessary for ICU messages to be handled correctly.
    // Prefer that over calling `html.visitAll` directly on this visitor.
    if (_requireContext && context == null) {
      throw StateError(
        'WhitespaceVisitor requires context. Visit via `visitAllWithSiblings` to get this context.',
      );
    }

    return false;
  }
}

InterpolatedTextToken _trimLeadingWhitespace(
  InterpolatedTextToken token,
  SiblingVisitorContext? context,
) {
  if (token.type != TokenType.TEXT) return token;

  final isFirstTokenInTag = context?.prev == null;
  if (!isFirstTokenInTag) return token;

  return _transformTextToken(token, (text) => text.trimLeft());
}

InterpolatedTextToken _trimTrailingWhitespace(
  InterpolatedTextToken token,
  SiblingVisitorContext? context,
) {
  if (token.type != TokenType.TEXT) return token;

  final isLastTokenInTag = context?.next == null;
  if (!isLastTokenInTag) return token;

  return _transformTextToken(token, (text) => text.trimRight());
}

String _trimLeadingAndTrailingWhitespace(
  String text,
  SiblingVisitorContext? context,
) {
  final isFirstTokenInTag = context?.prev == null;
  final isLastTokenInTag = context?.next == null;

  final maybeTrimmedStart = isFirstTokenInTag ? text.trimLeft() : text;
  final maybeTrimmed =
      isLastTokenInTag ? maybeTrimmedStart.trimRight() : maybeTrimmedStart;
  return maybeTrimmed;
}

TextToken _createWhitespaceProcessedTextToken(TextToken token) {
  return Token(
      token.type, [_processWhitespace(token.parts[0])], token.sourceSpan);
}

TextToken _transformTextToken(
  TextToken token,
  String Function(String parts) transform,
) {
  // `TextToken` only ever has one part as defined in its type, so we just transform the first element.
  return Token(token.type, [transform(token.parts[0])], token.sourceSpan);
}

String _processWhitespace(String text) {
  return replaceNgsp(text).replaceAll(_WS_REPLACE_REGEXP, ' ');
}

ParseTreeResult removeWhitespaces(
  ParseTreeResult htmlAstWithErrors,
  bool preserveSignificantWhitespace,
) {
  return ParseTreeResult(
    visitAllWithSiblings(
      WhitespaceVisitor(preserveSignificantWhitespace),
      htmlAstWithErrors.rootNodes,
    ).cast<html.Node>().toList(),
    htmlAstWithErrors.errors,
  );
}

class SiblingVisitorContext {
  SiblingVisitorContext(this.prev, this.next);

  final html.Node? prev;
  final html.Node? next;
}

List<Object?> visitAllWithSiblings(
    WhitespaceVisitor visitor, List<html.Node> nodes) {
  final result = <Object?>[];

  for (var i = 0; i < nodes.length; i++) {
    final ast = nodes[i];
    final context = SiblingVisitorContext(
      i > 0 ? nodes[i - 1] : null,
      i + 1 < nodes.length ? nodes[i + 1] : null,
    );
    final astResult = ast.visit(visitor, context);
    if (astResult != null && astResult != false) {
      result.add(astResult);
    }
  }
  return result;
}
