// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/xliff1_translation_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:convert';

import '../../../../../compiler/ml_parser/ast.dart';
import '../../../../../compiler/parse_util.dart';
import '../../../diagnostics.dart';
import '../base_visitor.dart';
import '../message_serialization/message_serializer.dart';
import 'serialize_translation_message.dart';
import 'translation_parser.dart';
import 'translation_utils.dart';

/// A translation parser that can load XLIFF 1.2 files.
///
/// https://docs.oasis-open.org/xliff/v1.2/os/xliff-core.html
/// https://docs.oasis-open.org/xliff/v1.2/xliff-profile-html/xliff-profile-html-1.2.html
class Xliff1TranslationParser
    implements TranslationParser<XmlTranslationParserHint> {
  @override
  ParseAnalysis<XmlTranslationParserHint> analyze(
      String filePath, String contents) {
    return canParseXml(filePath, contents, 'xliff', {'version': '1.2'});
  }

  @override
  ParsedTranslationBundle parse(
    String filePath,
    String contents,
    XmlTranslationParserHint hint,
  ) {
    return _extractBundle(hint);
  }

  ParsedTranslationBundle _extractBundle(XmlTranslationParserHint hint) {
    final element = hint.element;
    final diagnostics = Diagnostics();
    for (final e in hint.errors) {
      addParseError(diagnostics, e);
    }

    if (element.children.isEmpty) {
      addParseDiagnostic(
        diagnostics,
        element.sourceSpan,
        'Missing expected <file> element',
        ParseErrorLevel.WARNING,
      );
      return ParsedTranslationBundle(diagnostics: diagnostics);
    }

    final files =
        element.children.where(isNamedElement('file')).cast<Element>().toList();
    if (files.isEmpty) {
      addParseDiagnostic(
        diagnostics,
        element.sourceSpan,
        'No <file> elements found in <xliff>',
        ParseErrorLevel.WARNING,
      );
    } else if (files.length > 1) {
      addParseDiagnostic(
        diagnostics,
        files[1].sourceSpan,
        'More than one <file> element found in <xliff>',
        ParseErrorLevel.WARNING,
      );
    }

    final bundle = ParsedTranslationBundle(diagnostics: diagnostics);
    final translationVisitor = _XliffTranslationVisitor();
    final localesFound = <String>{};
    for (final file in files) {
      final locale = getAttribute(file, 'target-language');
      if (locale != null) {
        localesFound.add(locale);
        bundle.locale = locale;
      }
      visitAll(translationVisitor, file.children, bundle);
    }

    if (localesFound.length > 1) {
      addParseDiagnostic(
        diagnostics,
        element.sourceSpan,
        'More than one locale found in translation file: '
        '${jsonEncode(localesFound.toList())}. Using "${bundle.locale}"',
        ParseErrorLevel.WARNING,
      );
    }

    return bundle;
  }
}

class _XliffTranslationVisitor extends BaseVisitor {
  @override
  Object? visitElement(Element element, Object? context) {
    final bundle = context as ParsedTranslationBundle;
    if (element.name == 'trans-unit') {
      _visitTransUnitElement(element, bundle);
    } else {
      visitAll(this, element.children, bundle);
    }
    return null;
  }

  void _visitTransUnitElement(Element element, ParsedTranslationBundle bundle) {
    // Error if no `id` attribute
    final id = getAttribute(element, 'id');
    if (id == null) {
      addParseDiagnostic(
        bundle.diagnostics,
        element.sourceSpan,
        'Missing required "id" attribute on <trans-unit> element.',
        ParseErrorLevel.ERROR,
      );
      return;
    }

    // Error if there is already a translation with the same id
    if (bundle.translations[id] != null) {
      addParseDiagnostic(
        bundle.diagnostics,
        element.sourceSpan,
        'Duplicated translations for message "$id"',
        ParseErrorLevel.ERROR,
      );
      return;
    }

    var targetMessage = findNamedElement(element.children, 'target');
    if (targetMessage == null) {
      // Warn if there is no `<target>` child element
      addParseDiagnostic(
        bundle.diagnostics,
        element.sourceSpan,
        'Missing <target> element',
        ParseErrorLevel.WARNING,
      );

      // Fallback to the `<source>` element if available.
      targetMessage = findNamedElement(element.children, 'source');
      if (targetMessage == null) {
        // Error if there is neither `<target>` nor `<source>`.
        addParseDiagnostic(
          bundle.diagnostics,
          element.sourceSpan,
          'Missing required element: one of <target> or <source> is required',
          ParseErrorLevel.ERROR,
        );
        return;
      }
    }

    final result = serializeTranslationMessage(targetMessage, _xliff1Config);
    final translation = result.translation;
    if (translation != null) {
      bundle.translations[id] = translation;
    }
    addErrorsToBundle(bundle, result.parseErrors);
    addErrorsToBundle(bundle, result.serializeErrors);
  }
}

const MessageSerializerConfig _xliff1Config = MessageSerializerConfig(
  inlineElements: ['g', 'bx', 'ex', 'bpt', 'ept', 'ph', 'it', 'mrk'],
  placeholder: PlaceholderConfig(elementName: 'x', nameAttribute: 'id'),
);
