// Ported from angular/packages/compiler/src/render3/view/i18n/meta.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * The ml_parser AST still types its `i18n` fields as `Object?` (see the report of the i18n
//   port); values are read with `as i18n.I18nMeta?`.
// * The TS `I18nMeta` object type of this file is [I18nMetaInfo] (the name `I18nMeta` is taken by
//   the `Message | Node` union of i18n_ast).
// * `i18nMetaToJSDoc` (Closure `goog.getMsg` JSDoc) is not ported: ngx only emits `$localize`-style
//   messages.

import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_whitespaces.dart' show WhitespaceVisitor, visitAllWithSiblings;
import '../ml_parser/parser.dart' show ParseTreeResult;
import '../parse_util.dart';
import '../schema/trusted_types_sinks.dart' show isTrustedTypesSink;
import 'digest.dart';
import 'i18n_ast.dart' as i18n;
import 'i18n_parser.dart';
import 'i18n_util.dart';

/// Explicit metadata of a message (TS: the `I18nMeta` object type of meta.ts).
class I18nMetaInfo {
  const I18nMetaInfo({this.id, this.customId, this.legacyIds, this.description, this.meaning});

  final String? id;
  final String? customId;
  final List<String>? legacyIds;
  final String? description;
  final String? meaning;
}

VisitNodeFn _setI18nRefs(Map<html.Node, html.Node> originalNodeMap) {
  return (trimmedNode, i18nNode) {
    // We need to set i18n properties on the original, untrimmed AST nodes. The i18n nodes needs to
    // use the trimmed content for message IDs to make messages more stable to whitespace changes.
    // But we don't want to actually trim the content, so we can't use the trimmed HTML AST for
    // general code gen. Instead we map the trimmed HTML AST back to the original AST and then
    // attach the i18n nodes so we get trimmed i18n nodes on the original (untrimmed) HTML AST.
    final originalNode = originalNodeMap[trimmedNode] ?? trimmedNode;

    if (originalNode is html.NodeWithI18n) {
      final previous = originalNode.i18n;
      if (i18nNode is i18n.IcuPlaceholder && previous is i18n.Message) {
        // This html node represents an ICU but this is a second processing pass, and the legacy id
        // was computed in the previous pass and stored in the `i18n` property as a message.
        // We are about to wipe out that property so capture the previous message to be reused when
        // generating the message for this ICU later. See `_generateI18nMessage()`.
        i18nNode.previousMessage = previous;
      }
      originalNode.i18n = i18nNode;
    }
    return i18nNode;
  };
}

/// This visitor walks over HTML parse tree and converts information stored in
/// i18n-related attributes ("i18n" and "i18n-*") into i18n meta object that is
/// stored with other element's and attribute's information.
class I18nMetaVisitor extends html.Visitor {
  I18nMetaVisitor({
    this.keepI18nAttrs = false,
    this.enableI18nLegacyMessageIdFormat = false,
    this.preserveSignificantWhitespace = true,
    // When dropping significant whitespace we need to retain empty tokens or
    // else we won't be able to reuse source spans because empty tokens would be
    // removed and cause a mismatch. Unfortunately this still needs to be
    // configurable and sometimes needs to be set independently in order to make
    // sure the number of nodes don't change between parses, even when
    // `preserveSignificantWhitespace` changes.
    bool? retainEmptyTokens,
  }) : retainEmptyTokens = retainEmptyTokens ?? !preserveSignificantWhitespace;

  final bool keepI18nAttrs;
  final bool enableI18nLegacyMessageIdFormat;
  final bool preserveSignificantWhitespace;
  final bool retainEmptyTokens;

  // whether visited nodes contain i18n information
  bool hasI18nMeta = false;
  final List<ParseError> _errors = <ParseError>[];

  /// The message factory only depends on the (final) options, so it is created once instead of
  /// once per message as upstream does (the factory is stateless between messages).
  late final I18nMessageFactory _createI18nMessage = createI18nMessageFactory(
    retainEmptyTokens,
    /* preserveExpressionWhitespace */ preserveSignificantWhitespace,
  );

  /// [meta] is a `String` (an `i18n` attribute value), an [i18n.I18nMeta] from a previous pass, or
  /// `null` (TS: `''` default).
  i18n.Message _generateI18nMessage(
    List<html.Node> nodes, [
    Object? meta = '',
    VisitNodeFn? visitNodeFn,
  ]) {
    meta ??= '';
    final parsed = _parseMetadata(meta);
    final message = _createI18nMessage(
        nodes, parsed.meaning, parsed.description, parsed.customId, visitNodeFn);
    _setMessageId(message, meta);
    _setLegacyIds(message, meta);
    return message;
  }

  ParseTreeResult visitAllWithErrors(List<html.Node> nodes) {
    final result = [for (final node in nodes) node.visit(this, null)! as html.Node];
    return ParseTreeResult(result, _errors);
  }

  @override
  Object? visitElement(html.Element element, Object? context) {
    _visitElementLike(element);
    return element;
  }

  @override
  Object? visitExpansion(html.Expansion expansion, Object? context) {
    final currentMessage = context as i18n.Message?;
    i18n.Message message;
    final meta = expansion.i18n as i18n.I18nMeta?;
    hasI18nMeta = true;
    if (meta is i18n.IcuPlaceholder) {
      // set ICU placeholder name (e.g. "ICU_1"),
      // generated while processing root element contents,
      // so we can reference it when we output translation
      final name = meta.name;
      message = _generateI18nMessage(<html.Node>[expansion], meta);
      final icu = icuFromI18nMessage(message);
      icu.name = name;
      if (currentMessage != null) {
        // Also update the placeholderToMessage map with this new message
        currentMessage.placeholderToMessage[name] = message;
      }
    } else {
      // ICU is a top level message, try to use metadata from container element if provided via
      // `context` argument. Note: context may not be available for standalone ICUs (without
      // wrapping element), so fallback to ICU metadata in this case.
      message = _generateI18nMessage(<html.Node>[expansion], currentMessage ?? meta);
    }
    expansion.i18n = message;
    return expansion;
  }

  @override
  Object? visitText(html.Text text, Object? context) => text;

  @override
  Object? visitAttribute(html.Attribute attribute, Object? context) => attribute;

  @override
  Object? visitComment(html.Comment comment, Object? context) => comment;

  @override
  Object? visitExpansionCase(html.ExpansionCase expansionCase, Object? context) => expansionCase;

  @override
  Object? visitBlock(html.Block block, Object? context) {
    html.visitAll(this, block.children, context);
    return block;
  }

  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) => parameter;

  @override
  Object? visitLetDeclaration(html.LetDeclaration decl, Object? context) => decl;

  void _visitElementLike(html.Element node) {
    i18n.Message? message;

    if (hasI18nAttrs(node)) {
      hasI18nMeta = true;
      final attrs = <html.Attribute>[];
      final attrsMeta = <String, String>{};

      for (final attr in node.attrs) {
        if (attr.name == I18N_ATTR) {
          // root 'i18n' node attribute
          final Object i18nMeta = (node.i18n as i18n.I18nMeta?) ?? attr.value;

          // Generate a new AST with whitespace trimmed, but also generate a map
          // to correlate each new node to its original so we can apply i18n
          // information to the original node based on the trimmed content.
          //
          // `WhitespaceVisitor` removes *insignificant* whitespace as well as
          // significant whitespace. Enabling this visitor should be conditional
          // on `preserveWhitespace` rather than `preserveSignificantWhitespace`,
          // however this would be a breaking change for existing behavior where
          // `preserveWhitespace` was not respected correctly when generating
          // message IDs. This is really a bug but one we need to keep to maintain
          // backwards compatibility.
          final originalNodeMap = <html.Node, html.Node>{};
          final trimmedNodes = preserveSignificantWhitespace
              ? node.children
              : visitAllWithSiblings(
                  WhitespaceVisitor(false /* preserveSignificantWhitespace */, originalNodeMap),
                  node.children,
                ).cast<html.Node>().toList();
          message = _generateI18nMessage(trimmedNodes, i18nMeta, _setI18nRefs(originalNodeMap));
          if (message.nodes.isEmpty) {
            // Ignore the message if it is empty.
            message = null;
          }
          // Store the message on the element
          node.i18n = message;
        } else if (attr.name.startsWith(I18N_ATTR_PREFIX)) {
          // 'i18n-*' attributes
          final name = attr.name.substring(I18N_ATTR_PREFIX.length);
          if (isTrustedTypesSink(node.name, name) || _isPossibleEventHandler(name)) {
            _reportError(
              attr,
              "Translating attribute '$name' is disallowed for security reasons.",
            );
          } else {
            attrsMeta[name] = attr.value;
          }
        } else {
          // non-i18n attributes
          attrs.add(attr);
        }
      }

      // set i18n meta for attributes
      if (attrsMeta.isNotEmpty) {
        for (final attr in attrs) {
          final meta = attrsMeta[attr.name];
          // do not create translation for empty attributes
          if (meta != null && attr.value.isNotEmpty) {
            attr.i18n = _generateI18nMessage(
                <html.Node>[attr], (attr.i18n as i18n.I18nMeta?) ?? meta);
          }
        }
      }

      if (!keepI18nAttrs) {
        // update element's attributes,
        // keeping only non-i18n related ones
        node.attrs = attrs;
      }
    }
    html.visitAll(this, node.children, message);
  }

  /// Parse the general form `meta` passed into extract the explicit metadata needed to create a
  /// `Message`.
  ///
  /// There are three possibilities for the `meta` variable
  /// 1) a string from an `i18n` template attribute: parse it to extract the metadata values.
  /// 2) a `Message` from a previous processing pass: reuse the metadata values in the message.
  /// 4) other: ignore this and just process the message metadata as normal
  I18nMetaInfo _parseMetadata(Object meta) {
    if (meta is String) return parseI18nMeta(meta);
    if (meta is i18n.Message) {
      return I18nMetaInfo(
        id: meta.id,
        customId: meta.customId,
        legacyIds: meta.legacyIds,
        description: meta.description,
        meaning: meta.meaning,
      );
    }
    return const I18nMetaInfo();
  }

  /// Generate (or restore) message id if not specified already.
  void _setMessageId(i18n.Message message, Object meta) {
    if (message.id.isEmpty) {
      message.id = meta is i18n.Message && meta.id.isNotEmpty ? meta.id : decimalDigest(message);
    }
  }

  /// Update the `message` with a `legacyId` if necessary.
  ///
  /// [message] the message whose legacy id should be set
  /// [meta] information about the message being processed
  void _setLegacyIds(i18n.Message message, Object meta) {
    if (enableI18nLegacyMessageIdFormat) {
      message.legacyIds = <String>[computeDigest(message), computeDecimalDigest(message)];
    } else if (meta is! String) {
      // This occurs if we are doing the 2nd pass after whitespace removal (see `parseTemplate()` in
      // `packages/compiler/src/render3/view/template.ts`).
      // In that case we want to reuse the legacy message generated in the 1st pass (see
      // `setI18nRefs()`).
      final previousMessage = meta is i18n.Message
          ? meta
          : meta is i18n.IcuPlaceholder
              ? meta.previousMessage
              : null;
      message.legacyIds = previousMessage != null ? previousMessage.legacyIds : <String>[];
    }
  }

  void _reportError(html.Node node, String msg) {
    _errors.add(ParseError(node.sourceSpan, msg));
  }
}

/// I18n separators for metadata
const String _I18N_MEANING_SEPARATOR = '|';
const String _I18N_ID_SEPARATOR = '@@';

/// Parses i18n metas like:
///  - "@@id",
///  - "description[@@id]",
///  - "meaning|description[@@id]"
/// and returns an object with parsed output.
I18nMetaInfo parseI18nMeta([String? meta = '']) {
  String? customId;
  String? meaning;
  String? description;

  final trimmed = (meta ?? '').trim();
  if (trimmed.isNotEmpty) {
    final idIndex = trimmed.indexOf(_I18N_ID_SEPARATOR);
    final descIndex = trimmed.indexOf(_I18N_MEANING_SEPARATOR);
    String meaningAndDesc;
    if (idIndex > -1) {
      meaningAndDesc = trimmed.substring(0, idIndex);
      customId = trimmed.substring(idIndex + 2);
    } else {
      meaningAndDesc = trimmed;
      customId = '';
    }
    if (descIndex > -1) {
      // Note: `descIndex` is an index into the whole meta (TS slices `meaningAndDesc` with it, so a
      // `|` that only appears in the id part yields a description sliced past the end: '').
      meaning = _jsSlice(meaningAndDesc, 0, descIndex);
      description = _jsSlice(meaningAndDesc, descIndex + 1);
    } else {
      meaning = '';
      description = meaningAndDesc;
    }
  }

  return I18nMetaInfo(customId: customId, meaning: meaning, description: description);
}

/// JS `String.prototype.slice` for non-negative indices (clamped to the string length).
String _jsSlice(String s, int start, [int? end]) {
  final len = s.length;
  final from = start > len ? len : start;
  final to = end == null || end > len ? len : end;
  return to <= from ? '' : s.substring(from, to);
}

/// Check if the propertyName is a potential event handler.
/// We consider a property to be a potential event handler if its name is longer than 2 characters
/// and starts with 'on' (e.g. 'onclick', 'onload', etc.).
bool _isPossibleEventHandler(String propertyName) {
  final name = propertyName.toLowerCase();
  return name.length > 2 && name != 'only' && name.startsWith('on');
}
