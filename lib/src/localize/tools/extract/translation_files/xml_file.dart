// Ported from angular/packages/localize/tools/src/extract/translation_files/xml_file.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../compiler/i18n/serializers/xml_helper.dart' show escapeXml;

/// A tiny XML writer with indentation and whitespace preservation support.
class XmlFile {
  final StringBuffer _output =
      StringBuffer('<?xml version="1.0" encoding="UTF-8" ?>\n');
  String _indent = '';
  final List<String> _elements = <String>[];
  bool _preservingWhitespace = false;

  @override
  String toString() => _output.toString();

  /// Writes a start tag. Attributes whose value is `null` or empty are omitted (TS: falsy values).
  XmlFile startTag(
    String name, {
    Map<String, String?> attributes = const <String, String?>{},
    bool selfClosing = false,
    bool? preserveWhitespace,
  }) {
    if (!_preservingWhitespace) {
      _output.write(_indent);
    }

    _output
      ..write('<')
      ..write(name);

    attributes.forEach((attrName, attrValue) {
      if (attrValue != null && attrValue.isNotEmpty) {
        _output
          ..write(' ')
          ..write(attrName)
          ..write('="')
          ..write(escapeXml(attrValue))
          ..write('"');
      }
    });

    if (selfClosing) {
      _output.write('/>');
    } else {
      _output.write('>');
      _elements.add(name);
      _incIndent();
    }

    if (preserveWhitespace != null) {
      _preservingWhitespace = preserveWhitespace;
    }
    if (!_preservingWhitespace) {
      _output.write('\n');
    }
    return this;
  }

  XmlFile endTag(String name, {bool? preserveWhitespace}) {
    final expectedTag = _elements.isEmpty ? null : _elements.removeLast();
    if (expectedTag != name) {
      throw StateError(
          'Unexpected closing tag: "$name", expected: "$expectedTag"');
    }

    _decIndent();

    if (!_preservingWhitespace) {
      _output.write(_indent);
    }
    _output
      ..write('</')
      ..write(name)
      ..write('>');

    if (preserveWhitespace != null) {
      _preservingWhitespace = preserveWhitespace;
    }
    if (!_preservingWhitespace) {
      _output.write('\n');
    }
    return this;
  }

  XmlFile text(String str) {
    _output.write(escapeXml(str));
    return this;
  }

  XmlFile rawText(String str) {
    _output.write(str);
    return this;
  }

  void _incIndent() {
    _indent = '$_indent  ';
  }

  void _decIndent() {
    _indent =
        _indent.length >= 2 ? _indent.substring(0, _indent.length - 2) : '';
  }
}
