// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/xtb_translation_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../../compiler/ml_parser/ast.dart';
import '../../../../../compiler/parse_util.dart';
import '../../../diagnostics.dart';
import '../../../path_utils.dart';
import '../base_visitor.dart';
import '../message_serialization/message_serializer.dart';
import 'serialize_translation_message.dart';
import 'translation_parser.dart';
import 'translation_utils.dart';

/// A translation parser that can load XTB files.
///
/// http://cldr.unicode.org/development/development-process/design-proposals/xmb
class XtbTranslationParser
    implements TranslationParser<XmlTranslationParserHint> {
  @override
  ParseAnalysis<XmlTranslationParserHint> analyze(
      String filePath, String contents) {
    final extension = extname(filePath);
    if (extension != '.xtb' && extension != '.xmb') {
      final diagnostics = Diagnostics();
      diagnostics.warn('Must have xtb or xmb extension.');
      return CannotParseAnalysis(diagnostics);
    }
    return canParseXml(
        filePath, contents, 'translationbundle', const <String, String>{});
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
    final langAttr =
        element.attrs.where((attr) => attr.name == 'lang').firstOrNull;
    final bundle = ParsedTranslationBundle(locale: langAttr?.value);
    for (final e in hint.errors) {
      addParseError(bundle.diagnostics, e);
    }

    final bundleVisitor = _XtbVisitor();
    visitAll(bundleVisitor, element.children, bundle);
    return bundle;
  }
}

class _XtbVisitor extends BaseVisitor {
  @override
  Object? visitElement(Element element, Object? context) {
    final bundle = context as ParsedTranslationBundle;
    switch (element.name) {
      case 'translation':
        // Error if no `id` attribute
        final id = getAttribute(element, 'id');
        if (id == null) {
          addParseDiagnostic(
            bundle.diagnostics,
            element.sourceSpan,
            'Missing required "id" attribute on <translation> element.',
            ParseErrorLevel.ERROR,
          );
          return null;
        }

        // Error if there is already a translation with the same id
        if (bundle.translations[id] != null) {
          addParseDiagnostic(
            bundle.diagnostics,
            element.sourceSpan,
            'Duplicated translations for message "$id"',
            ParseErrorLevel.ERROR,
          );
          return null;
        }

        final result = serializeTranslationMessage(element, _xtbConfig);
        final translation = result.translation;
        if (result.parseErrors.isNotEmpty) {
          // We only want to warn (not error) if there were problems parsing the translation for
          // XTB formatted files. See https://github.com/angular/angular/issues/14046.
          bundle.diagnostics.warn(_computeParseWarning(id, result.parseErrors));
        } else if (translation != null) {
          // Only store the translation if there were no parse errors
          bundle.translations[id] = translation;
        }
        addErrorsToBundle(bundle, result.serializeErrors);
        break;

      default:
        addParseDiagnostic(
          bundle.diagnostics,
          element.sourceSpan,
          'Unexpected <${element.name}> tag.',
          ParseErrorLevel.ERROR,
        );
    }
    return null;
  }
}

const MessageSerializerConfig _xtbConfig = MessageSerializerConfig(
  inlineElements: <String>[],
  placeholder: PlaceholderConfig(elementName: 'ph', nameAttribute: 'name'),
);

String _computeParseWarning(String id, List<ParseError> errors) {
  final msg = errors.map((e) => e.toString()).join('\n');
  return 'Could not parse message with id "$id" - perhaps it has an unrecognised ICU format?\n'
      '$msg';
}
