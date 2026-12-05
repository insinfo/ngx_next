// Ported from angular/packages/localize/tools/src/extract/translation_files/xliff2_translation_serializer.ts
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

/// This is the maximum number of characters that can appear in a legacy XLIFF 2.0 message id.
const int _MAX_LEGACY_XLIFF_2_MESSAGE_LENGTH = 20;

final RegExp _NON_DIGIT = RegExp('[^0-9]');

/// A translation serializer that can write translations in XLIFF 2 format.
///
/// https://docs.oasis-open.org/xliff/xliff-core/v2.0/os/xliff-core-v2.0-os.html
///
/// See `Xliff2TranslationParser`.
class Xliff2TranslationSerializer implements TranslationSerializer {
  Xliff2TranslationSerializer(
    this._sourceLocale,
    this._basePath,
    this._useLegacyIds, [
    this._formatOptions = const <String, String>{},
  ]) {
    // Upstream passes the XLIFF 1.2 serializer name here too (kept for identical error messages).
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
  int _currentPlaceholderId = 0;

  @override
  String serialize(List<ParsedMessage> messages) {
    final messageGroups = consolidateMessages(messages, _getMessageId);
    final xml = XmlFile();
    xml.startTag('xliff', attributes: {
      'version': '2.0',
      'xmlns': 'urn:oasis:names:tc:xliff:document:2.0',
      'srcLang': _sourceLocale,
    });
    // NOTE: the `original` property is set to the legacy `ng.template` value for backward
    // compatibility.
    // We could compute the file from the `message.location` property, but there could
    // be multiple values for this in the collection of `messages`. In that case we would probably
    // need to change the serializer to output a new `<file>` element for each collection of
    // messages that come from a particular original file, and the translation file parsers may
    // not
    xml.startTag('file', attributes: {
      'id': 'ngi18n',
      'original': 'ng.template',
      ..._formatOptions,
    });
    for (final duplicateMessages in messageGroups) {
      final message = duplicateMessages[0];
      final id = _getMessageId(message);

      xml.startTag('unit', attributes: {'id': id});
      final messagesWithLocations =
          duplicateMessages.where(hasLocation).toList();
      final meaning = message.meaning;
      final description = message.description;
      final hasMeaning = meaning != null && meaning.isNotEmpty;
      final hasDescription = description != null && description.isNotEmpty;
      if (hasMeaning || hasDescription || messagesWithLocations.isNotEmpty) {
        xml.startTag('notes');

        // Write all the locations
        for (final m in messagesWithLocations) {
          final location = m.location!;
          final start = location.start;
          final end = location.end;
          final endLineString =
              end.line != start.line ? ',${end.line + 1}' : '';
          _serializeNote(
            xml,
            'location',
            '${relativePath(_basePath, location.file)}:${start.line + 1}$endLineString',
          );
        }

        if (hasDescription) {
          _serializeNote(xml, 'description', description);
        }
        if (hasMeaning) {
          _serializeNote(xml, 'meaning', meaning);
        }
        xml.endTag('notes');
      }
      xml.startTag('segment');
      xml.startTag('source', preserveWhitespace: true);
      _serializeMessage(xml, message);
      xml.endTag('source', preserveWhitespace: false);
      xml.endTag('segment');
      xml.endTag('unit');
    }
    xml.endTag('file');
    xml.endTag('xliff');
    return xml.toString();
  }

  void _serializeMessage(XmlFile xml, ParsedMessage message) {
    _currentPlaceholderId = 0;
    final length = message.messageParts.length - 1;
    for (var i = 0; i < length; i++) {
      _serializeTextPart(xml, message.messageParts[i]);
      final name = message.placeholderNames[i];
      final associatedMessageId = message.associatedMessageIds?[name];
      _serializePlaceholder(
          xml, name, message.substitutionLocations, associatedMessageId);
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
    XmlFile xml,
    String placeholderName,
    Map<String, SourceLocation?>? substitutionLocations,
    String? associatedMessageId,
  ) {
    final text = substitutionLocations?[placeholderName]?.text;

    if (placeholderName.startsWith('START_')) {
      // Replace the `START` with `CLOSE` and strip off any `_1` ids from the end.
      final closingPlaceholderName = placeholderName
          .replaceFirst(_START, 'CLOSE')
          .replaceFirst(_ID_SUFFIX, '');
      final closingText = substitutionLocations?[closingPlaceholderName]?.text;
      final attrs = <String, String>{
        'id': '${_currentPlaceholderId++}',
        'equivStart': placeholderName,
        'equivEnd': closingPlaceholderName,
      };
      final type = _getTypeForPlaceholder(placeholderName);
      if (type != null) {
        attrs['type'] = type;
      }
      if (text != null) {
        attrs['dispStart'] = text;
      }
      if (closingText != null) {
        attrs['dispEnd'] = closingText;
      }
      xml.startTag('pc', attributes: attrs);
    } else if (placeholderName.startsWith('CLOSE_')) {
      xml.endTag('pc');
    } else {
      final attrs = <String, String>{
        'id': '${_currentPlaceholderId++}',
        'equiv': placeholderName,
      };
      final type = _getTypeForPlaceholder(placeholderName);
      if (type != null) {
        attrs['type'] = type;
      }
      if (text != null) {
        attrs['disp'] = text;
      }
      if (associatedMessageId != null) {
        attrs['subFlows'] = associatedMessageId;
      }
      xml.startTag('ph', attributes: attrs, selfClosing: true);
    }
  }

  void _serializeNote(XmlFile xml, String name, String value) {
    xml.startTag('note',
        attributes: {'category': name}, preserveWhitespace: true);
    xml.text(value);
    xml.endTag('note', preserveWhitespace: false);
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
  /// An Xliff 2.0 legacy message id is a 64 bit number encoded as a decimal string, which will have
  /// at most 20 digits, since 2^65-1 = 36,893,488,147,419,103,231. This digest is based on:
  /// https://github.com/google/closure-compiler/blob/master/src/com/google/javascript/jscomp/GoogleJsMessageIdGenerator.java
  String _getMessageId(ParsedMessage message) {
    final customId = message.customId;
    if (customId != null && customId.isNotEmpty) return customId;
    if (_useLegacyIds) {
      for (final id in message.legacyIds ?? const <String>[]) {
        if (id.length <= _MAX_LEGACY_XLIFF_2_MESSAGE_LENGTH &&
            !_NON_DIGIT.hasMatch(id)) {
          // TS: `find(...) || message.id`; an empty legacy id is falsy and falls through.
          if (id.isNotEmpty) return id;
          break;
        }
      }
    }
    return message.id;
  }
}

final RegExp _START = RegExp('^START');
final RegExp _ID_SUFFIX = RegExp(r'_\d+$');
final RegExp _START_OR_CLOSE = RegExp('^(START_|CLOSE_)');

/// Compute the value of the `type` attribute from the `placeholder` name.
///
/// If the tag is not known but starts with `TAG_`, `START_TAG_` or `CLOSE_TAG_` then the type is
/// `other`. Certain formatting tags (e.g. bold, italic, etc) have type `fmt`. Line-breaks, images
/// and links are special cases.
String? _getTypeForPlaceholder(String placeholder) {
  final tag = placeholder
      .replaceFirst(_START_OR_CLOSE, '')
      .replaceFirst(_ID_SUFFIX, '');
  switch (tag) {
    case 'BOLD_TEXT':
    case 'EMPHASISED_TEXT':
    case 'ITALIC_TEXT':
    case 'LINE_BREAK':
    case 'STRIKETHROUGH_TEXT':
    case 'UNDERLINED_TEXT':
      return 'fmt';
    case 'TAG_IMG':
      return 'image';
    case 'LINK':
      return 'link';
    default:
      return _START_OR_CLOSE.hasMatch(placeholder) ? 'other' : null;
  }
}
