// Ported from angular/packages/localize/tools/src/extract/translation_files/xliff1_translation_serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../messages.dart';
import '../../path_utils.dart';
import 'format_options.dart';
import 'icu_parsing.dart';
import 'translation_serializer.dart';
import 'utils.dart';
import 'xml_file.dart';

/// This is the number of characters that a legacy Xliff 1.2 message id has.
const int _LEGACY_XLIFF_MESSAGE_LENGTH = 40;

/// A translation serializer that can write XLIFF 1.2 formatted files.
///
/// https://docs.oasis-open.org/xliff/v1.2/os/xliff-core.html
/// https://docs.oasis-open.org/xliff/v1.2/xliff-profile-html/xliff-profile-html-1.2.html
///
/// See `Xliff1TranslationParser`.
class Xliff1TranslationSerializer implements TranslationSerializer {
  Xliff1TranslationSerializer(
    this._sourceLocale,
    this._basePath,
    this._useLegacyIds, [
    this._formatOptions = const <String, String>{},
  ]) {
    validateOptions(
        'Xliff1TranslationSerializer',
        [
          ('xml:space', ['preserve']),
        ],
        _formatOptions);
  }

  final String _sourceLocale;
  final String _basePath;
  final bool _useLegacyIds;
  final FormatOptions _formatOptions;

  @override
  String serialize(List<ParsedMessage> messages) {
    final messageGroups = consolidateMessages(messages, _getMessageId);
    final xml = XmlFile();
    xml.startTag('xliff', attributes: {
      'version': '1.2',
      'xmlns': 'urn:oasis:names:tc:xliff:document:1.2',
    });
    // NOTE: the `original` property is set to the legacy `ng2.template` value for backward
    // compatibility.
    // We could compute the file from the `message.location` property, but there could
    // be multiple values for this in the collection of `messages`. In that case we would probably
    // need to change the serializer to output a new `<file>` element for each collection of
    // messages that come from a particular original file, and the translation file parsers may not
    // be able to cope with this.
    xml.startTag('file', attributes: {
      'source-language': _sourceLocale,
      'datatype': 'plaintext',
      'original': 'ng2.template',
      ..._formatOptions,
    });
    xml.startTag('body');
    for (final duplicateMessages in messageGroups) {
      final message = duplicateMessages[0];
      final id = _getMessageId(message);

      xml.startTag('trans-unit', attributes: {'id': id, 'datatype': 'html'});
      xml.startTag('source', preserveWhitespace: true);
      _serializeMessage(xml, message);
      xml.endTag('source', preserveWhitespace: false);

      // Write all the locations
      for (final m in duplicateMessages) {
        final location = m.location;
        if (location != null) _serializeLocation(xml, location);
      }

      final description = message.description;
      if (description != null && description.isNotEmpty) {
        _serializeNote(xml, 'description', description);
      }
      final meaning = message.meaning;
      if (meaning != null && meaning.isNotEmpty) {
        _serializeNote(xml, 'meaning', meaning);
      }
      xml.endTag('trans-unit');
    }
    xml.endTag('body');
    xml.endTag('file');
    xml.endTag('xliff');
    return xml.toString();
  }

  void _serializeMessage(XmlFile xml, ParsedMessage message) {
    final length = message.messageParts.length - 1;
    for (var i = 0; i < length; i++) {
      _serializeTextPart(xml, message.messageParts[i]);
      final name = message.placeholderNames[i];
      final location = message.substitutionLocations?[name];
      final associatedMessageId = message.associatedMessageIds?[name];
      _serializePlaceholder(xml, name, location?.text, associatedMessageId);
    }
    if (length >= 0) _serializeTextPart(xml, message.messageParts[length]);
  }

  void _serializeTextPart(XmlFile xml, String text) {
    final pieces = extractIcuPlaceholders(text);
    final length = pieces.length - 1;
    for (var i = 0; i < length; i += 2) {
      xml.text(pieces[i]);
      _serializePlaceholder(xml, pieces[i + 1], null, null);
    }
    xml.text(pieces[length]);
  }

  void _serializePlaceholder(
      XmlFile xml, String id, String? text, String? associatedId) {
    final attrs = <String, String>{'id': id};
    final ctype = _getCtypeForPlaceholder(id);
    if (ctype != null) {
      attrs['ctype'] = ctype;
    }
    if (text != null) {
      attrs['equiv-text'] = text;
    }
    if (associatedId != null) {
      attrs['xid'] = associatedId;
    }
    xml.startTag('x', attributes: attrs, selfClosing: true);
  }

  void _serializeNote(XmlFile xml, String name, String value) {
    xml.startTag('note',
        attributes: {'priority': '1', 'from': name}, preserveWhitespace: true);
    xml.text(value);
    xml.endTag('note', preserveWhitespace: false);
  }

  void _serializeLocation(XmlFile xml, SourceLocation location) {
    xml.startTag('context-group', attributes: {'purpose': 'location'});
    _renderContext(xml, 'sourcefile', relativePath(_basePath, location.file));
    final endLineString = location.end.line != location.start.line
        ? ',${location.end.line + 1}'
        : '';
    _renderContext(
        xml, 'linenumber', '${location.start.line + 1}$endLineString');
    xml.endTag('context-group');
  }

  void _renderContext(XmlFile xml, String type, String value) {
    xml.startTag('context',
        attributes: {'context-type': type}, preserveWhitespace: true);
    xml.text(value);
    xml.endTag('context', preserveWhitespace: false);
  }

  /// Get the id for the given [message].
  ///
  /// If there was a custom id provided, use that.
  ///
  /// If we have requested legacy message ids, then try to return the appropriate id
  /// from the list of legacy ids that were extracted.
  ///
  /// Otherwise return the canonical message id.
  ///
  /// An Xliff 1.2 legacy message id is a hex encoded SHA-1 string, which is 40 characters long. See
  /// https://csrc.nist.gov/csrc/media/publications/fips/180/4/final/documents/fips180-4-draft-aug2014.pdf
  String _getMessageId(ParsedMessage message) {
    final customId = message.customId;
    if (customId != null && customId.isNotEmpty) return customId;
    if (_useLegacyIds) {
      for (final id in message.legacyIds ?? const <String>[]) {
        if (id.length == _LEGACY_XLIFF_MESSAGE_LENGTH) return id;
      }
    }
    return message.id;
  }
}

final RegExp _START_OR_CLOSE = RegExp('^(START_|CLOSE_)');

/// Compute the value of the `ctype` attribute from the `placeholder` name.
///
/// The placeholder can take the following forms:
///
/// - `START_BOLD_TEXT`/`END_BOLD_TEXT`
/// - `TAG_<ELEMENT_NAME>`
/// - `START_TAG_<ELEMENT_NAME>`
/// - `CLOSE_TAG_<ELEMENT_NAME>`
///
/// In these cases the element name of the tag is extracted from the placeholder name and returned
/// as `x-<element_name>`.
///
/// Line breaks and images are special cases.
String? _getCtypeForPlaceholder(String placeholder) {
  final tag = placeholder.replaceFirst(_START_OR_CLOSE, '');
  switch (tag) {
    case 'LINE_BREAK':
      return 'lb';
    case 'TAG_IMG':
      return 'image';
    default:
      // TS: `tag.replace(/^TAG_(.+)/, (_, tagName) => tagName.toLowerCase())`; `TAG_` alone does
      // not match and is returned unchanged.
      final String? element = tag.startsWith('TAG_')
          ? (tag.length > 4 ? tag.substring(4).toLowerCase() : tag)
          : _TAG_MAP[tag];
      if (element == null) {
        return null;
      }
      return 'x-$element';
  }
}

const Map<String, String> _TAG_MAP = <String, String>{
  'LINK': 'a',
  'BOLD_TEXT': 'b',
  'EMPHASISED_TEXT': 'em',
  'HEADING_LEVEL1': 'h1',
  'HEADING_LEVEL2': 'h2',
  'HEADING_LEVEL3': 'h3',
  'HEADING_LEVEL4': 'h4',
  'HEADING_LEVEL5': 'h5',
  'HEADING_LEVEL6': 'h6',
  'HORIZONTAL_RULE': 'hr',
  'ITALIC_TEXT': 'i',
  'LIST_ITEM': 'li',
  'MEDIA_LINK': 'link',
  'ORDERED_LIST': 'ol',
  'PARAGRAPH': 'p',
  'QUOTATION': 'q',
  'STRIKETHROUGH_TEXT': 's',
  'SMALL_TEXT': 'small',
  'SUBSTRIPT': 'sub',
  'SUPERSCRIPT': 'sup',
  'TABLE_BODY': 'tbody',
  'TABLE_CELL': 'td',
  'TABLE_FOOTER': 'tfoot',
  'TABLE_HEADER_CELL': 'th',
  'TABLE_HEADER': 'thead',
  'TABLE_ROW': 'tr',
  'MONOSPACED_TEXT': 'tt',
  'UNDERLINED_TEXT': 'u',
  'UNORDERED_LIST': 'ul',
};
