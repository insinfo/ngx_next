// Ported from angular/packages/compiler/src/i18n/i18n_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../expression_parser/lexer.dart' as expr_lexer;
import '../expression_parser/parser.dart' as expr_parser;
import '../expression_parser/serializer.dart' show serialize;
import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_tags.dart' show getHtmlTagDefinition;
import '../ml_parser/tokens.dart';
import '../parse_util.dart';
import 'i18n_ast.dart' as i18n;
import 'serializers/placeholder.dart';

final expr_parser.Parser _expParser = expr_parser.Parser(expr_lexer.Lexer());

typedef VisitNodeFn = i18n.Node Function(html.Node html, i18n.Node i18n);

/// Converts html nodes to an i18n [i18n.Message].
typedef I18nMessageFactory = i18n.Message Function(
  List<html.Node> nodes,
  String? meaning,
  String? description,
  String? customId, [
  VisitNodeFn? visitNodeFn,
]);

/// Returns a function converting html nodes to an i18n Message
I18nMessageFactory createI18nMessageFactory(
  bool retainEmptyTokens,
  bool preserveExpressionWhitespace,
) {
  final visitor = _I18nVisitor(_expParser, retainEmptyTokens, preserveExpressionWhitespace);
  return (nodes, meaning, description, customId, [visitNodeFn]) =>
      visitor.toI18nMessage(nodes, meaning ?? '', description ?? '', customId ?? '', visitNodeFn);
}

class _I18nMessageVisitorContext {
  _I18nMessageVisitorContext(this.isIcu, this.visitNodeFn);

  final bool isIcu;
  int icuDepth = 0;
  final PlaceholderRegistry placeholderRegistry = PlaceholderRegistry();
  final Map<String, i18n.MessagePlaceholder> placeholderToContent =
      <String, i18n.MessagePlaceholder>{};
  final Map<String, i18n.Message> placeholderToMessage = <String, i18n.Message>{};
  final VisitNodeFn visitNodeFn;
}

i18n.Node _noopVisitNodeFn(html.Node html, i18n.Node i18n) => i18n;

class _I18nVisitor extends html.Visitor {
  _I18nVisitor(
    this._expressionParser,
    this._retainEmptyTokens,
    this._preserveExpressionWhitespace,
  );

  final expr_parser.Parser _expressionParser;
  final bool _retainEmptyTokens;
  final bool _preserveExpressionWhitespace;

  i18n.Message toI18nMessage(
    List<html.Node> nodes,
    String meaning,
    String description,
    String customId,
    VisitNodeFn? visitNodeFn,
  ) {
    final context = _I18nMessageVisitorContext(
      nodes.length == 1 && nodes[0] is html.Expansion,
      visitNodeFn ?? _noopVisitNodeFn,
    );

    final i18nodes = html.visitAll(this, nodes, context).cast<i18n.Node>().toList();

    return i18n.Message(
      i18nodes,
      context.placeholderToContent,
      context.placeholderToMessage,
      meaning,
      description,
      customId,
    );
  }

  @override
  i18n.Node visitElement(html.Element el, Object? context) =>
      _visitElementLike(el, context! as _I18nMessageVisitorContext);

  @override
  i18n.Node visitAttribute(html.Attribute attribute, Object? context) {
    final ctx = context! as _I18nMessageVisitorContext;
    final valueTokens = attribute.valueTokens;
    final node = valueTokens == null || valueTokens.length == 1
        ? i18n.Text(attribute.value, attribute.valueSpan ?? attribute.sourceSpan)
        : _visitTextWithInterpolation(
            valueTokens,
            attribute.valueSpan ?? attribute.sourceSpan,
            ctx,
            attribute.i18n as i18n.I18nMeta?,
          );
    return ctx.visitNodeFn(attribute, node);
  }

  @override
  i18n.Node visitText(html.Text text, Object? context) {
    final ctx = context! as _I18nMessageVisitorContext;
    final node = text.tokens.length == 1
        ? i18n.Text(text.value, text.sourceSpan)
        : _visitTextWithInterpolation(
            text.tokens, text.sourceSpan, ctx, text.i18n as i18n.I18nMeta?);
    return ctx.visitNodeFn(text, node);
  }

  @override
  i18n.Node? visitComment(html.Comment comment, Object? context) => null;

  @override
  i18n.Node visitExpansion(html.Expansion icu, Object? context) {
    final ctx = context! as _I18nMessageVisitorContext;
    ctx.icuDepth++;
    final i18nIcuCases = <String, i18n.Node>{};
    final i18nIcu = i18n.Icu(icu.switchValue, icu.type, i18nIcuCases, icu.sourceSpan);
    for (final caze in icu.cases) {
      i18nIcuCases[caze.value] = i18n.Container(
        // TS maps every case node (`node.visit(this, context)`) without filtering; a comment in an
        // ICU case would yield `null` there (and crash later). Such nodes carry no content, so
        // they are dropped here.
        <i18n.Node>[
          for (final node in caze.expression)
            if (node.visit(this, ctx) case final i18n.Node n) n,
        ],
        caze.expSourceSpan,
      );
    }
    ctx.icuDepth--;

    if (ctx.isIcu || ctx.icuDepth > 0) {
      // Returns an ICU node when:
      // - the message (vs a part of the message) is an ICU message, or
      // - the ICU message is nested.
      final expPh = ctx.placeholderRegistry.getUniquePlaceholder('VAR_${icu.type}');
      i18nIcu.expressionPlaceholder = expPh;
      ctx.placeholderToContent[expPh] =
          i18n.MessagePlaceholder(icu.switchValue, icu.switchValueSourceSpan);
      return ctx.visitNodeFn(icu, i18nIcu);
    }

    // Else returns a placeholder
    // ICU placeholders should not be replaced with their original content but with their
    // translations.
    // TODO(vicb): add a html.Node -> i18n.Message cache to avoid having to re-create the msg
    final phName = ctx.placeholderRegistry.getPlaceholderName('ICU', icu.sourceSpan.toString());
    ctx.placeholderToMessage[phName] = toI18nMessage(<html.Node>[icu], '', '', '', null);
    final node = i18n.IcuPlaceholder(i18nIcu, phName, icu.sourceSpan);
    return ctx.visitNodeFn(icu, node);
  }

  @override
  i18n.Node visitExpansionCase(html.ExpansionCase expansionCase, Object? context) {
    throw StateError('Unreachable code');
  }

  @override
  i18n.Node visitBlock(html.Block block, Object? context) {
    final ctx = context! as _I18nMessageVisitorContext;
    final children = html.visitAll(this, block.children, ctx).cast<i18n.Node>().toList();

    if (block.name == 'switch') {
      return i18n.Container(children, block.sourceSpan);
    }

    // Note: `getStartBlockPlaceholderName` sorts `parameters` in place, exactly like the TS
    // implementation (the sorted list is the one stored on the placeholder).
    final parameters = [for (final param in block.parameters) param.expression];
    final startPhName =
        ctx.placeholderRegistry.getStartBlockPlaceholderName(block.name, parameters);
    final closePhName = ctx.placeholderRegistry.getCloseBlockPlaceholderName(block.name);

    ctx.placeholderToContent[startPhName] =
        i18n.MessagePlaceholder(block.startSourceSpan.toString(), block.startSourceSpan);

    final endSourceSpan = block.endSourceSpan;
    ctx.placeholderToContent[closePhName] = i18n.MessagePlaceholder(
      endSourceSpan != null ? endSourceSpan.toString() : '}',
      endSourceSpan ?? block.sourceSpan,
    );

    final node = i18n.BlockPlaceholder(
      block.name,
      parameters,
      startPhName,
      closePhName,
      children,
      block.sourceSpan,
      block.startSourceSpan,
      block.endSourceSpan,
    );
    return ctx.visitNodeFn(block, node);
  }

  @override
  i18n.Node visitBlockParameter(html.BlockParameter parameter, Object? context) {
    throw StateError('Unreachable code');
  }

  @override
  i18n.Node? visitLetDeclaration(html.LetDeclaration decl, Object? context) => null;

  i18n.Node _visitElementLike(html.Element node, _I18nMessageVisitorContext context) {
    final children = html.visitAll(this, node.children, context).cast<i18n.Node>().toList();
    final attrs = <String, String>{};

    final nodeName = node.name;
    final isVoid = getHtmlTagDefinition(node.name).isVoid;

    for (final attr in node.attrs) {
      // Do not visit the attributes, translatable ones are top-level ASTs
      attrs[attr.name] = attr.value;
    }

    final startPhName =
        context.placeholderRegistry.getStartTagPlaceholderName(nodeName, attrs, isVoid);
    context.placeholderToContent[startPhName] =
        i18n.MessagePlaceholder(node.startSourceSpan.toString(), node.startSourceSpan);

    var closePhName = '';

    if (!isVoid) {
      closePhName = context.placeholderRegistry.getCloseTagPlaceholderName(nodeName);
      context.placeholderToContent[closePhName] =
          i18n.MessagePlaceholder('</$nodeName>', node.endSourceSpan ?? node.sourceSpan);
    }

    final i18nNode = i18n.TagPlaceholder(
      nodeName,
      attrs,
      startPhName,
      closePhName,
      children,
      isVoid,
      node.sourceSpan,
      node.startSourceSpan,
      node.endSourceSpan,
    );
    return context.visitNodeFn(node, i18nNode);
  }

  /// Convert, text and interpolated tokens up into text and placeholder pieces.
  ///
  /// [tokens] The text and interpolated tokens.
  /// [sourceSpan] The span of the whole of the `text` string.
  /// [context] The current context of the visitor, used to compute and store placeholders.
  /// [previousI18n] Any i18n metadata associated with this `text` from a previous pass.
  i18n.Node _visitTextWithInterpolation(
    List<Token> tokens,
    ParseSourceSpan sourceSpan,
    _I18nMessageVisitorContext context,
    i18n.I18nMeta? previousI18n,
  ) {
    // Return a sequence of `Text` and `Placeholder` nodes grouped in a `Container`.
    final nodes = <i18n.Node>[];
    // We will only create a container if there are actually interpolations,
    // so this flag tracks that.
    var hasInterpolation = false;
    for (final token in tokens) {
      switch (token.type) {
        case TokenType.INTERPOLATION:
        case TokenType.ATTR_VALUE_INTERPOLATION:
          hasInterpolation = true;
          final parts = token.parts;
          final startMarker = parts[0];
          final expression = parts[1];
          // An unterminated interpolation has no end marker: TS destructures `undefined` and
          // interpolates it as the string "undefined" below.
          final endMarker = parts.length > 2 ? parts[2] : 'undefined';
          final baseName = _extractPlaceholderName(expression) ?? 'INTERPOLATION';
          final phName = context.placeholderRegistry.getPlaceholderName(baseName, expression);

          if (_preserveExpressionWhitespace) {
            context.placeholderToContent[phName] =
                i18n.MessagePlaceholder(parts.join(''), token.sourceSpan);
            nodes.add(i18n.Placeholder(expression, phName, token.sourceSpan));
          } else {
            final normalized = normalizeExpression(token);
            context.placeholderToContent[phName] =
                i18n.MessagePlaceholder('$startMarker$normalized$endMarker', token.sourceSpan);
            nodes.add(i18n.Placeholder(normalized, phName, token.sourceSpan));
          }
        default:
          // Try to merge text tokens with previous tokens. We do this even for all tokens
          // when `retainEmptyTokens == true` because whitespace tokens may have non-zero
          // length, but will be trimmed by `WhitespaceVisitor` in one extraction pass and
          // be considered "empty" there. Therefore a whitespace token with
          // `retainEmptyTokens === true` should be treated like an empty token and either
          // retained or merged into the previous node. Since extraction does two passes with
          // different trimming behavior, the second pass needs to have identical node count
          // to reuse source spans, so we need this check to get the same answer when both
          // trimming and not trimming.
          final text = token.parts[0];
          if (text.isNotEmpty || _retainEmptyTokens) {
            // This token is text or an encoded entity.
            // If it is following on from a previous text node then merge it into that node
            // Otherwise, if it is following an interpolation, then add a new node.
            final previous = nodes.isEmpty ? null : nodes[nodes.length - 1];
            if (previous is i18n.Text) {
              previous.value += text;
              previous.sourceSpan = ParseSourceSpan(
                previous.sourceSpan.start,
                token.sourceSpan.end,
                previous.sourceSpan.fullStart,
                previous.sourceSpan.details,
              );
            } else {
              nodes.add(i18n.Text(text, token.sourceSpan));
            }
          } else {
            // Retain empty tokens to avoid breaking dropping entire nodes such that source
            // spans should not be reusable across multiple parses of a template. We *should*
            // do this all the time, however we need to maintain backwards compatibility
            // with existing message IDs so we can't do it by default and should only enable
            // this when removing significant whitespace.
            if (_retainEmptyTokens) {
              nodes.add(i18n.Text(text, token.sourceSpan));
            }
          }
      }
    }

    if (hasInterpolation) {
      // Whitespace removal may have invalidated the interpolation source-spans.
      _reusePreviousSourceSpans(nodes, previousI18n);
      return i18n.Container(nodes, sourceSpan);
    } else {
      // TS returns `nodes[0]`. Without interpolation, multi-token values come from encoded
      // entities whose decoded text is never empty, so `nodes` always has an element here.
      return nodes[0];
    }
  }

  /// Normalize expression whitespace by parsing and re-serializing it. This makes
  /// message IDs more durable to insignificant whitespace changes.
  String normalizeExpression(Token token) {
    final expression = token.parts[1];
    final expr = _expressionParser.parseBinding(
      expression,
      /* location */ token.sourceSpan,
      /* absoluteOffset */ token.sourceSpan.start.offset,
    );
    return serialize(expr);
  }
}

/// Re-use the source-spans from [previousI18n] metadata for the [nodes].
///
/// Whitespace removal can invalidate the source-spans of interpolation nodes, so we
/// reuse the source-span stored from a previous pass before the whitespace was removed.
void _reusePreviousSourceSpans(List<i18n.Node> nodes, i18n.I18nMeta? previousI18n) {
  if (previousI18n is i18n.Message) {
    // The `previousI18n` is an i18n `Message`, so we are processing an `Attribute` with i18n
    // metadata. The `Message` should consist only of a single `Container` that contains the
    // parts (`Text` and `Placeholder`) to process.
    _assertSingleContainerMessage(previousI18n);
    previousI18n = previousI18n.nodes[0];
  }

  if (previousI18n is i18n.Container) {
    // The `previousI18n` is a `Container`, which means that this is a second i18n extraction pass
    // after whitespace has been removed from the AST nodes.
    _assertEquivalentNodes(previousI18n.children, nodes);

    // Reuse the source-spans from the first pass.
    for (var i = 0; i < nodes.length; i++) {
      nodes[i].sourceSpan = previousI18n.children[i].sourceSpan;
    }
  }
}

/// Asserts that the [message] contains exactly one `Container` node.
void _assertSingleContainerMessage(i18n.Message message) {
  final nodes = message.nodes;
  if (nodes.length != 1 || nodes[0] is! i18n.Container) {
    throw StateError(
      'Unexpected previous i18n message - expected it to consist of only a single `Container` node.',
    );
  }
}

/// Asserts that the [previousNodes] and [nodes] collections have the same number of elements and
/// corresponding elements have the same node type.
void _assertEquivalentNodes(List<i18n.Node> previousNodes, List<i18n.Node> nodes) {
  if (previousNodes.length != nodes.length) {
    throw StateError('''
The number of i18n message children changed between first and second pass.

First pass (${previousNodes.length} tokens):
${previousNodes.map((node) => '"${node.sourceSpan}"').join('\n')}

Second pass (${nodes.length} tokens):
${nodes.map((node) => '"${node.sourceSpan}"').join('\n')}'''
        .trim());
  }
  for (var i = 0; i < previousNodes.length; i++) {
    if (nodes[i].runtimeType != previousNodes[i].runtimeType) {
      throw StateError(
          'The types of the i18n message children changed between first and second pass.');
    }
  }
}

final RegExp _CUSTOM_PH_EXP =
    RegExp(r'''\/\/[\s\S]*i18n[\s\S]*\([\s\S]*ph[\s\S]*=[\s\S]*("|')([\s\S]*?)\1[\s\S]*\)''');

/// TS: `input.split(_CUSTOM_PH_EXP)[2]`, i.e. the second capture group of the first match (or
/// `undefined`). An empty name falls back to `INTERPOLATION` at the call site (`|| 'INTERPOLATION'`).
String? _extractPlaceholderName(String input) {
  final match = _CUSTOM_PH_EXP.firstMatch(input);
  final name = match?.group(2);
  return name == null || name.isEmpty ? null : name;
}
