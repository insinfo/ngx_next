// Ported from angular/packages/localize/tools/src/extract/translation_files/xmb_translation_serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../messages.dart';
import '../../path_utils.dart';
import 'icu_parsing.dart';
import 'translation_serializer.dart';
import 'utils.dart';
import 'xml_file.dart';

/// The `handler` attribute written on the `<messagebundle>` element.
const String XMB_HANDLER = 'angular';

final RegExp _NON_DIGIT = RegExp('[^0-9]');

/// A translation serializer that can write files in XMB format.
///
/// http://cldr.unicode.org/development/development-process/design-proposals/xmb
///
/// See `XmbTranslationParser`.
class XmbTranslationSerializer implements TranslationSerializer {
  XmbTranslationSerializer(this._basePath, this._useLegacyIds);

  final String _basePath;
  final bool _useLegacyIds;

  @override
  String serialize(List<ParsedMessage> messages) {
    final messageGroups = consolidateMessages(messages, _getMessageId);
    final xml = XmlFile();
    xml.rawText(
      '<!DOCTYPE messagebundle [\n'
      '<!ELEMENT messagebundle (msg)*>\n'
      '<!ATTLIST messagebundle class CDATA #IMPLIED>\n'
      '\n'
      '<!ELEMENT msg (#PCDATA|ph|source)*>\n'
      '<!ATTLIST msg id CDATA #IMPLIED>\n'
      '<!ATTLIST msg seq CDATA #IMPLIED>\n'
      '<!ATTLIST msg name CDATA #IMPLIED>\n'
      '<!ATTLIST msg desc CDATA #IMPLIED>\n'
      '<!ATTLIST msg meaning CDATA #IMPLIED>\n'
      '<!ATTLIST msg obsolete (obsolete) #IMPLIED>\n'
      '<!ATTLIST msg xml:space (default|preserve) "default">\n'
      '<!ATTLIST msg is_hidden CDATA #IMPLIED>\n'
      '\n'
      '<!ELEMENT source (#PCDATA)>\n'
      '\n'
      '<!ELEMENT ph (#PCDATA|ex)*>\n'
      '<!ATTLIST ph name CDATA #REQUIRED>\n'
      '\n'
      '<!ELEMENT ex (#PCDATA)>\n'
      ']>\n',
    );
    xml.startTag('messagebundle', attributes: {'handler': XMB_HANDLER});
    for (final duplicateMessages in messageGroups) {
      final message = duplicateMessages[0];
      final id = _getMessageId(message);
      xml.startTag(
        'msg',
        attributes: {
          'id': id,
          'desc': message.description,
          'meaning': message.meaning
        },
        preserveWhitespace: true,
      );
      final location = message.location;
      if (location != null) {
        _serializeLocation(xml, location);
      }
      _serializeMessage(xml, message);
      xml.endTag('msg', preserveWhitespace: false);
    }
    xml.endTag('messagebundle');
    return xml.toString();
  }

  void _serializeLocation(XmlFile xml, SourceLocation location) {
    xml.startTag('source');
    final endLineString = location.end.line != location.start.line
        ? ',${location.end.line + 1}'
        : '';
    // NOTE: upstream writes the zero-based start line here (unlike the XLIFF serializers).
    xml.text(
        '${relativePath(_basePath, location.file)}:${location.start.line}$endLineString');
    xml.endTag('source');
  }

  void _serializeMessage(XmlFile xml, ParsedMessage message) {
    final length = message.messageParts.length - 1;
    for (var i = 0; i < length; i++) {
      _serializeTextPart(xml, message.messageParts[i]);
      xml.startTag('ph',
          attributes: {'name': message.placeholderNames[i]}, selfClosing: true);
    }
    if (length >= 0) _serializeTextPart(xml, message.messageParts[length]);
  }

  void _serializeTextPart(XmlFile xml, String text) {
    final pieces = extractIcuPlaceholders(text);
    final length = pieces.length - 1;
    for (var i = 0; i < length; i += 2) {
      xml.text(pieces[i]);
      xml.startTag('ph',
          attributes: {'name': pieces[i + 1]}, selfClosing: true);
    }
    xml.text(pieces[length]);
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
  /// An XMB legacy message id is a 64 bit number encoded as a decimal string, which will have
  /// at most 20 digits, since 2^65-1 = 36,893,488,147,419,103,231. This digest is based on:
  /// https://github.com/google/closure-compiler/blob/master/src/com/google/javascript/jscomp/GoogleJsMessageIdGenerator.java
  String _getMessageId(ParsedMessage message) {
    final customId = message.customId;
    if (customId != null && customId.isNotEmpty) return customId;
    if (_useLegacyIds) {
      for (final id in message.legacyIds ?? const <String>[]) {
        if (id.length <= 20 && !_NON_DIGIT.hasMatch(id)) {
          // TS: `find(...) || message.id`; an empty legacy id is falsy and falls through.
          if (id.isNotEmpty) return id;
          break;
        }
      }
    }
    return message.id;
  }
}
