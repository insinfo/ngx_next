// Ported from:
//   * angular/packages/compiler/src/render3/view/i18n/localize_utils.ts
//   * angular/packages/compiler/src/render3/view/i18n/icu_serializer.ts
//   * the `$localize` parts of angular/packages/compiler/src/output/output_ast.ts
//     (`LiteralPiece`, `PlaceholderPiece`, `LocalizedString.serializeI18nHead()`,
//     `LocalizedString.serializeI18nTemplatePart()`, `createCookedRawString()`).
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// ngx has no output AST: [LocalizedMessage] is the code generator facing model of a
// `$localize`-tagged message. Its [LocalizedMessage.toTemplateStringsArray] gives exactly the
// cooked/raw strings Angular emits in the tagged template literal, which ngx emits as a
// `const TemplateStringsArray(...)` (runtime translation) or uses to look up / inline a translation
// at build time (compile-time translation).

import '../../localize/messages.dart'
    show ID_SEPARATOR, LEGACY_ID_INDICATOR, MEANING_SEPARATOR, TemplateStringsArray;
import '../parse_util.dart';
import 'digest.dart' show computeMsgId;
import 'i18n_ast.dart' as i18n;
import 'i18n_util.dart' show formatI18nPlaceholderName;
import 'js_compat.dart';

/// A literal (static text) piece of a localized message.
class LiteralPiece {
  LiteralPiece(this.text, this.sourceSpan);

  String text;
  ParseSourceSpan sourceSpan;
}

/// A placeholder piece of a localized message.
class PlaceholderPiece {
  /// Create a new instance of a `PlaceholderPiece`.
  ///
  /// [text] the name of this placeholder (e.g. `PH_1`).
  /// [sourceSpan] the location of this placeholder in its localized message the source code.
  /// [associatedMessage] reference to another message that this placeholder is associated with.
  /// The `associatedMessage` is mainly used to provide a relationship to an ICU message that has
  /// been extracted out from the message containing the placeholder.
  PlaceholderPiece(this.text, this.sourceSpan, [this.associatedMessage]);

  String text;
  ParseSourceSpan sourceSpan;
  i18n.Message? associatedMessage;
}

/// The result of [serializeI18nMessageForLocalize].
class LocalizeMessagePieces {
  LocalizeMessagePieces(this.messageParts, this.placeHolders);

  final List<LiteralPiece> messageParts;
  final List<PlaceholderPiece> placeHolders;
}

/// A structure to hold the cooked and raw strings of a template literal element, along with its
/// source-span range.
class CookedRawString {
  CookedRawString(this.cooked, this.raw, this.range);

  final String cooked;
  final String raw;
  final ParseSourceSpan? range;
}

/// A `$localize` tagged message (TS: `o.LocalizedString` without the expressions).
class LocalizedMessage {
  LocalizedMessage(this.metaBlock, this.messageParts, this.placeHolderNames, [this.sourceSpan]);

  /// Builds the localized message of [message] (TS: `createLocalizeStatements()`).
  factory LocalizedMessage.fromMessage(i18n.Message message) {
    final pieces = serializeI18nMessageForLocalize(message);
    return LocalizedMessage(
        message, pieces.messageParts, pieces.placeHolders, getLocalizeSourceSpan(message));
  }

  /// The message whose `meaning`, `description`, `customId` and `legacyIds` form the metadata
  /// block (TS: `I18nMeta`, in practice the `i18n.Message`).
  final i18n.Message metaBlock;
  final List<LiteralPiece> messageParts;
  final List<PlaceholderPiece> placeHolderNames;
  final ParseSourceSpan? sourceSpan;

  /// Serialize the given `meta` and `messagePart` into "cooked" and "raw" strings that can be used
  /// in a `$localize` tagged string. The format of the metadata is the same as that parsed by
  /// `parseI18nMeta()`.
  CookedRawString serializeI18nHead() {
    final meta = metaBlock;
    var block = meta.description;
    if (meta.meaning.isNotEmpty) {
      block = '${meta.meaning}$MEANING_SEPARATOR$block';
    }
    if (meta.customId.isNotEmpty) {
      block = '$block$ID_SEPARATOR${meta.customId}';
    }
    for (final legacyId in meta.legacyIds) {
      block = '$block$LEGACY_ID_INDICATOR$legacyId';
    }
    return createCookedRawString(block, messageParts[0].text, getMessagePartSourceSpan(0));
  }

  ParseSourceSpan? getMessagePartSourceSpan(int i) =>
      i < messageParts.length ? messageParts[i].sourceSpan : sourceSpan;

  ParseSourceSpan? getPlaceholderSourceSpan(int i) =>
      i < placeHolderNames.length ? placeHolderNames[i].sourceSpan : sourceSpan;

  /// Serialize the given `placeholderName` and `messagePart` into "cooked" and "raw" strings that
  /// can be used in a `$localize` tagged string.
  ///
  /// The format is `:<placeholder-name>[@@<associated-id>]:`.
  ///
  /// The `associated-id` is the message id of the (usually an ICU) message to which this
  /// placeholder refers.
  ///
  /// [partIndex] The index of the message part to serialize.
  CookedRawString serializeI18nTemplatePart(int partIndex) {
    final placeholder = placeHolderNames[partIndex - 1];
    final messagePart = messageParts[partIndex];
    var metaBlock = placeholder.text;
    final associated = placeholder.associatedMessage;
    if (associated != null && associated.legacyIds.isEmpty) {
      metaBlock += '$ID_SEPARATOR${computeMsgId(associated.messageString, associated.meaning)}';
    }
    return createCookedRawString(
        metaBlock, messagePart.text, getMessagePartSourceSpan(partIndex));
  }

  /// The cooked and raw strings of the whole tagged template literal.
  TemplateStringsArray toTemplateStringsArray() {
    final head = serializeI18nHead();
    final cooked = <String>[head.cooked];
    final raw = <String>[head.raw];
    for (var i = 1; i < messageParts.length; i++) {
      final part = serializeI18nTemplatePart(i);
      cooked.add(part.cooked);
      raw.add(part.raw);
    }
    return TemplateStringsArray(cooked, raw);
  }
}

String _escapeSlashes(String str) => str.replaceAll(r'\', r'\\');
String _escapeStartingColon(String str) => str.startsWith(':') ? '\\$str' : str;
String _escapeColons(String str) => str.replaceAll(':', r'\:');
String _escapeForTemplateLiteral(String str) =>
    str.replaceAll('`', r'\`').replaceAll(r'${', r'$\{');

/// Creates a `{cooked, raw}` object from the `metaBlock` and `messagePart`.
///
/// The `raw` text must have various character sequences escaped:
/// * "\" would otherwise indicate that the next character is a control character.
/// * "`" and "${" are template string control sequences that would otherwise prematurely indicate
///   the end of a message part.
/// * ":" inside a metablock would prematurely indicate the end of the metablock.
/// * ":" at the start of a messagePart with no metablock would erroneously indicate the start of a
///   metablock.
///
/// [metaBlock] Any metadata that should be prepended to the string
/// [messagePart] The message part of the string
CookedRawString createCookedRawString(
    String metaBlock, String messagePart, ParseSourceSpan? range) {
  if (metaBlock.isEmpty) {
    return CookedRawString(
      messagePart,
      _escapeForTemplateLiteral(_escapeStartingColon(_escapeSlashes(messagePart))),
      range,
    );
  } else {
    return CookedRawString(
      ':$metaBlock:$messagePart',
      _escapeForTemplateLiteral(
          ':${_escapeColons(_escapeSlashes(metaBlock))}:${_escapeSlashes(messagePart)}'),
      range,
    );
  }
}

/// This visitor walks over an i18n tree, capturing literal strings and placeholders.
/// The result can be used for generating the `$localize` tagged template literals.
class _LocalizeSerializerVisitor implements i18n.Visitor {
  _LocalizeSerializerVisitor(this._placeholderToMessage, this._pieces);

  final Map<String, i18n.Message> _placeholderToMessage;

  /// [LiteralPiece]s and [PlaceholderPiece]s.
  final List<Object> _pieces;

  @override
  Object? visitText(i18n.Text text, [Object? context]) {
    final last = _pieces.isEmpty ? null : _pieces[_pieces.length - 1];
    if (last is LiteralPiece) {
      // Two literal pieces in a row means that there was some comment node in-between.
      last.text += text.value;
    } else {
      final sourceSpan = ParseSourceSpan(
        text.sourceSpan.fullStart,
        text.sourceSpan.end,
        text.sourceSpan.fullStart,
        text.sourceSpan.details,
      );
      _pieces.add(LiteralPiece(text.value, sourceSpan));
    }
    return null;
  }

  @override
  Object? visitContainer(i18n.Container container, [Object? context]) {
    for (final child in container.children) {
      child.visit(this);
    }
    return null;
  }

  @override
  Object? visitIcu(i18n.Icu icu, [Object? context]) {
    _pieces.add(LiteralPiece(serializeIcuNode(icu), icu.sourceSpan));
    return null;
  }

  @override
  Object? visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) {
    _pieces.add(_createPlaceholderPiece(ph.startName, ph.startSourceSpan ?? ph.sourceSpan));
    if (!ph.isVoid) {
      for (final child in ph.children) {
        child.visit(this);
      }
      _pieces.add(_createPlaceholderPiece(ph.closeName, ph.endSourceSpan ?? ph.sourceSpan));
    }
    return null;
  }

  @override
  Object? visitPlaceholder(i18n.Placeholder ph, [Object? context]) {
    _pieces.add(_createPlaceholderPiece(ph.name, ph.sourceSpan));
    return null;
  }

  @override
  Object? visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) {
    _pieces.add(_createPlaceholderPiece(ph.startName, ph.startSourceSpan ?? ph.sourceSpan));
    for (final child in ph.children) {
      child.visit(this);
    }
    _pieces.add(_createPlaceholderPiece(ph.closeName, ph.endSourceSpan ?? ph.sourceSpan));
    return null;
  }

  @override
  Object? visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) {
    _pieces.add(
        _createPlaceholderPiece(ph.name, ph.sourceSpan, _placeholderToMessage[ph.name]));
    return null;
  }

  PlaceholderPiece _createPlaceholderPiece(
    String name,
    ParseSourceSpan sourceSpan, [
    i18n.Message? associatedMessage,
  ]) =>
      PlaceholderPiece(
        formatI18nPlaceholderName(name, /* useCamelCase */ false),
        sourceSpan,
        associatedMessage,
      );
}

/// Serialize an i18n message into two arrays: messageParts and placeholders.
/// These arrays will be used to generate `$localize` tagged template literals.
LocalizeMessagePieces serializeI18nMessageForLocalize(i18n.Message message) {
  final pieces = <Object>[];
  final serializerVisitor = _LocalizeSerializerVisitor(message.placeholderToMessage, pieces);
  for (final node in message.nodes) {
    node.visit(serializerVisitor);
  }
  return _processMessagePieces(pieces);
}

/// The source span of the whole message (TS: `getSourceSpan()` of localize_utils.ts).
ParseSourceSpan getLocalizeSourceSpan(i18n.Message message) {
  final startNode = message.nodes[0];
  final endNode = message.nodes[message.nodes.length - 1];
  return ParseSourceSpan(
    startNode.sourceSpan.fullStart,
    endNode.sourceSpan.end,
    startNode.sourceSpan.fullStart,
    startNode.sourceSpan.details,
  );
}

/// Convert the list of serialized MessagePieces into two arrays.
///
/// One contains the literal string pieces and the other the placeholders that will be replaced by
/// expressions when rendering `$localize` tagged template literals.
LocalizeMessagePieces _processMessagePieces(List<Object> pieces) {
  final messageParts = <LiteralPiece>[];
  final placeHolders = <PlaceholderPiece>[];

  if (pieces.isNotEmpty && pieces[0] is PlaceholderPiece) {
    // The first piece was a placeholder so we need to add an initial empty message part.
    messageParts.add(_createEmptyMessagePart((pieces[0] as PlaceholderPiece).sourceSpan.start));
  }

  for (var i = 0; i < pieces.length; i++) {
    final part = pieces[i];
    if (part is LiteralPiece) {
      messageParts.add(part);
    } else {
      placeHolders.add(part as PlaceholderPiece);
      if (i > 0 && pieces[i - 1] is PlaceholderPiece) {
        // There were two placeholders in a row, so we need to add an empty message part.
        messageParts
            .add(_createEmptyMessagePart((pieces[i - 1] as PlaceholderPiece).sourceSpan.end));
      }
    }
  }
  if (pieces.isNotEmpty && pieces[pieces.length - 1] is PlaceholderPiece) {
    // The last piece was a placeholder so we need to add a final empty message part.
    messageParts.add(
        _createEmptyMessagePart((pieces[pieces.length - 1] as PlaceholderPiece).sourceSpan.end));
  }
  return LocalizeMessagePieces(messageParts, placeHolders);
}

LiteralPiece _createEmptyMessagePart(ParseLocation location) =>
    LiteralPiece('', ParseSourceSpan(location, location));

class _IcuSerializerVisitor implements i18n.Visitor {
  @override
  String visitText(i18n.Text text, [Object? context]) => text.value;

  @override
  String visitContainer(i18n.Container container, [Object? context]) =>
      container.children.map((child) => child.visit(this)).join('');

  @override
  String visitIcu(i18n.Icu icu, [Object? context]) {
    final strCases = [
      for (final k in jsObjectKeys(icu.cases)) '$k {${icu.cases[k]!.visit(this)}}',
    ];
    return '{${jsUndefinedToString(icu.expressionPlaceholder)}, ${icu.type}, '
        '${strCases.join(' ')}}';
  }

  @override
  String visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) => ph.isVoid
      ? _formatPh(ph.startName)
      : '${_formatPh(ph.startName)}'
          '${ph.children.map((child) => child.visit(this)).join('')}'
          '${_formatPh(ph.closeName)}';

  @override
  String visitPlaceholder(i18n.Placeholder ph, [Object? context]) => _formatPh(ph.name);

  @override
  String visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) =>
      '${_formatPh(ph.startName)}'
      '${ph.children.map((child) => child.visit(this)).join('')}'
      '${_formatPh(ph.closeName)}';

  @override
  String visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) => _formatPh(ph.name);

  String _formatPh(String value) =>
      '{${formatI18nPlaceholderName(value, /* useCamelCase */ false)}}';
}

final _IcuSerializerVisitor _icuSerializer = _IcuSerializerVisitor();

String serializeIcuNode(i18n.Icu icu) => icu.visit(_icuSerializer)! as String;
