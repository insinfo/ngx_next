// Ported from angular/packages/compiler/src/ml_parser/tokens.ts
// ignore_for_file: constant_identifier_names

import '../expression_parser/parser.dart' show ExpressionInterpolatedToken;
import '../parse_util.dart';

enum TokenType {
  TAG_OPEN_START,
  TAG_OPEN_END,
  TAG_OPEN_END_VOID,
  TAG_CLOSE,
  INCOMPLETE_TAG_OPEN,
  TEXT,
  ESCAPABLE_RAW_TEXT,
  RAW_TEXT,
  INTERPOLATION,
  ENCODED_ENTITY,
  COMMENT_START,
  COMMENT_END,
  IN_ELEMENT_COMMENT,
  CDATA_START,
  CDATA_END,
  ATTR_NAME,
  ATTR_QUOTE,
  ATTR_VALUE_TEXT,
  ATTR_VALUE_INTERPOLATION,
  DOC_TYPE,
  EXPANSION_FORM_START,
  EXPANSION_CASE_VALUE,
  EXPANSION_CASE_EXP_START,
  EXPANSION_CASE_EXP_END,
  EXPANSION_FORM_END,
  BLOCK_OPEN_START,
  BLOCK_OPEN_END,
  BLOCK_CLOSE,
  BLOCK_PARAMETER,
  INCOMPLETE_BLOCK_OPEN,
  LET_START,
  LET_VALUE,
  LET_END,
  INCOMPLETE_LET,
  PROCESSING_INSTRUCTION,
  EOF,
}

/// A lexer token.
///
/// In TypeScript `Token` is a discriminated union of interfaces sharing the
/// `TokenBase` shape (`type`, `parts`, `sourceSpan`). In Dart there is a single
/// [Token] class; the meaning of [parts] depends on [type] and is documented on
/// the typedefs below (which mirror the TS interface names).
///
/// Both [type] and [sourceSpan] are mutable, as in TS: the lexer downgrades
/// some tokens (e.g. `TAG_OPEN_START` -> `INCOMPLETE_TAG_OPEN`) after the fact,
/// and merges adjacent text tokens by extending their span.
class Token implements ExpressionInterpolatedToken {
  Token(this.type, this.parts, this.sourceSpan);

  TokenType type;
  @override
  List<String> parts;
  @override
  ParseSourceSpan sourceSpan;

  /// Lets interpolated text/attribute tokens be passed straight to the expression parser
  /// (TS: `token.type === TokenType.ENCODED_ENTITY`).
  @override
  bool get isEncodedEntity => type == TokenType.ENCODED_ENTITY;

  @override
  String toString() => 'Token(${type.name}, $parts)';
}

/// Alias kept for parity with the TS `TokenBase` interface.
typedef TokenBase = Token;

/// parts: `[prefix, name]`
typedef TagOpenStartToken = Token;

/// parts: `[]`
typedef TagOpenEndToken = Token;

/// parts: `[]`
typedef TagOpenEndVoidToken = Token;

/// parts: `[prefix, name]`
typedef TagCloseToken = Token;

/// parts: `[prefix, name]`
typedef IncompleteTagOpenToken = Token;

/// type: TEXT | ESCAPABLE_RAW_TEXT | RAW_TEXT. parts: `[text]`
typedef TextToken = Token;

/// parts: `[startMarker, expression, endMarker]` or `[startMarker, expression]`
typedef InterpolationToken = Token;

/// parts: `[decoded, encoded]`
typedef EncodedEntityToken = Token;

/// parts: `[]`
typedef CommentStartToken = Token;

/// parts: `[]`
typedef CommentEndToken = Token;

/// parts: `[content, type]` where type is `'single'` or `'multi'`.
typedef InElementCommentToken = Token;

/// parts: `[]`
typedef CdataStartToken = Token;

/// parts: `[]`
typedef CdataEndToken = Token;

/// parts: `[prefix, name]`
typedef AttributeNameToken = Token;

/// parts: `[quote]` where quote is `'` or `"`.
typedef AttributeQuoteToken = Token;

/// parts: `[value]`
typedef AttributeValueTextToken = Token;

/// parts: `[startMarker, expression, endMarker]` or `[startMarker, expression]`
typedef AttributeValueInterpolationToken = Token;

/// parts: `[content]`
typedef DocTypeToken = Token;

/// parts: `[]`
typedef ExpansionFormStartToken = Token;

/// parts: `[value]`
typedef ExpansionCaseValueToken = Token;

/// parts: `[]`
typedef ExpansionCaseExpressionStartToken = Token;

/// parts: `[]`
typedef ExpansionCaseExpressionEndToken = Token;

/// parts: `[]`
typedef ExpansionFormEndToken = Token;

/// parts: `[]`
typedef EndOfFileToken = Token;

/// parts: `[expression]`
typedef BlockParameterToken = Token;

/// parts: `[name]`
typedef BlockOpenStartToken = Token;

/// parts: `[]`
typedef BlockOpenEndToken = Token;

/// parts: `[]`
typedef BlockCloseToken = Token;

/// parts: `[name]`
typedef IncompleteBlockOpenToken = Token;

/// parts: `[name]`
typedef LetStartToken = Token;

/// parts: `[value]`
typedef LetValueToken = Token;

/// parts: `[]`
typedef LetEndToken = Token;

/// parts: `[name]`
typedef IncompleteLetToken = Token;

/// parts: `[content]`
typedef ProcessingInstructionToken = Token;

/// TextToken | InterpolationToken | EncodedEntityToken
typedef InterpolatedTextToken = Token;

/// AttributeValueTextToken | AttributeValueInterpolationToken | EncodedEntityToken
typedef InterpolatedAttributeToken = Token;
