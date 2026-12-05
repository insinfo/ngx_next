// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/xliff2_translation_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../../compiler/ml_parser/ast.dart';
import '../../../../../compiler/parse_util.dart';
import '../../../diagnostics.dart';
import '../base_visitor.dart';
import '../message_serialization/message_serializer.dart';
import 'serialize_translation_message.dart';
import 'translation_parser.dart';
import 'translation_utils.dart';

/// A translation parser that can load translations from XLIFF 2 files.
///
/// https://docs.oasis-open.org/xliff/xliff-core/v2.0/os/xliff-core-v2.0-os.html
class Xliff2TranslationParser
    implements TranslationParser<XmlTranslationParserHint> {
  @override
  ParseAnalysis<XmlTranslationParserHint> analyze(
      String filePath, String contents) {
    return canParseXml(filePath, contents, 'xliff', {'version': '2.0'});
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

    final locale = getAttribute(element, 'trgLang');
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

    final bundle =
        ParsedTranslationBundle(locale: locale, diagnostics: diagnostics);
    final translationVisitor = _Xliff2TranslationVisitor();
    for (final file in files) {
      visitAll(translationVisitor, file.children,
          _TranslationVisitorContext(bundle, null));
    }
    return bundle;
  }
}

class _TranslationVisitorContext {
  _TranslationVisitorContext(this.bundle, this.unit);

  final ParsedTranslationBundle bundle;
  final String? unit;
}

class _Xliff2TranslationVisitor extends BaseVisitor {
  @override
  Object? visitElement(Element element, Object? context) {
    final ctx = context as _TranslationVisitorContext;
    final bundle = ctx.bundle;
    if (element.name == 'unit') {
      _visitUnitElement(element, bundle);
    } else if (element.name == 'segment') {
      _visitSegmentElement(element, bundle, ctx.unit);
    } else {
      visitAll(
          this, element.children, _TranslationVisitorContext(bundle, ctx.unit));
    }
    return null;
  }

  void _visitUnitElement(Element element, ParsedTranslationBundle bundle) {
    // Error if no `id` attribute
    final externalId = getAttribute(element, 'id');
    if (externalId == null) {
      addParseDiagnostic(
        bundle.diagnostics,
        element.sourceSpan,
        'Missing required "id" attribute on <trans-unit> element.',
        ParseErrorLevel.ERROR,
      );
      return;
    }

    // Error if there is already a translation with the same id
    if (bundle.translations[externalId] != null) {
      addParseDiagnostic(
        bundle.diagnostics,
        element.sourceSpan,
        'Duplicated translations for message "$externalId"',
        ParseErrorLevel.ERROR,
      );
      return;
    }

    visitAll(
        this, element.children, _TranslationVisitorContext(bundle, externalId));
  }

  void _visitSegmentElement(
      Element element, ParsedTranslationBundle bundle, String? unit) {
    // A `<segment>` element must be below a `<unit>` element
    if (unit == null) {
      addParseDiagnostic(
        bundle.diagnostics,
        element.sourceSpan,
        'Invalid <segment> element: should be a child of a <unit> element.',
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

    final result = serializeTranslationMessage(targetMessage, _xliff2Config);
    final translation = result.translation;
    if (translation != null) {
      bundle.translations[unit] = translation;
    }
    addErrorsToBundle(bundle, result.parseErrors);
    addErrorsToBundle(bundle, result.serializeErrors);
  }
}

const MessageSerializerConfig _xliff2Config = MessageSerializerConfig(
  inlineElements: ['cp', 'sc', 'ec', 'mrk', 'sm', 'em'],
  placeholder: PlaceholderConfig(
      elementName: 'ph', nameAttribute: 'equiv', bodyAttribute: 'disp'),
  placeholderContainer: PlaceholderContainerConfig(
    elementName: 'pc',
    startAttribute: 'equivStart',
    endAttribute: 'equivEnd',
  ),
);
