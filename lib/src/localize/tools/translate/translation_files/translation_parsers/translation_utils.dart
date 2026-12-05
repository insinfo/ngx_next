// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/translation_utils.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../../compiler/ml_parser/ast.dart';
import '../../../../../compiler/ml_parser/lexer.dart';
import '../../../../../compiler/ml_parser/parser.dart';
import '../../../../../compiler/ml_parser/xml_parser.dart';
import '../../../../../compiler/parse_util.dart';
import '../../../diagnostics.dart';
import 'translation_parser.dart';

String getAttrOrThrow(Element element, String attrName) {
  final attrValue = getAttribute(element, attrName);
  if (attrValue == null) {
    throw ParseError(
        element.sourceSpan, 'Missing required "$attrName" attribute:');
  }
  return attrValue;
}

String? getAttribute(Element element, String attrName) {
  for (final attr in element.attrs) {
    if (attr.name == attrName) return attr.value;
  }
  return null;
}

/// Parse the "contents" of an XML element.
///
/// This would be equivalent to parsing the `innerHTML` string of an HTML document.
///
/// [element] The element whose inner range we want to parse.
/// Returns a collection of parsed nodes and errors that were parsed from the element contents.
ParseTreeResult parseInnerRange(Element element) {
  final xmlParser = XmlParser();
  final xml = xmlParser.parse(
    element.sourceSpan.start.file.content,
    element.sourceSpan.start.file.url,
    TokenizeOptions(
        tokenizeExpansionForms: true, range: _getInnerRange(element)),
  );
  return xml;
}

/// Compute a [LexerRange] that contains all the children of the given [element].
LexerRange _getInnerRange(Element element) {
  final start = element.startSourceSpan.end;
  final end = element.endSourceSpan!.start;
  return LexerRange(
    startPos: start.offset,
    startLine: start.line,
    startCol: start.col,
    endPos: end.offset,
  );
}

/// This "hint" object is used to pass information from `analyze()` to `parse()` for
/// `TranslationParser`s that expect XML contents.
///
/// This saves the `parse()` method from having to re-parse the XML.
class XmlTranslationParserHint {
  XmlTranslationParserHint(this.element, this.errors);

  final Element element;
  final List<ParseError> errors;
}

/// Can this XML be parsed for translations, given the expected `rootNodeName` and expected root
/// node `attributes` that should appear in the file.
///
/// [filePath] The path to the file being checked.
/// [contents] The contents of the file being checked.
/// [rootNodeName] The expected name of an XML root node that should exist.
/// [attributes] The attributes (and their values) that should appear on the root node.
/// Returns the `XmlTranslationParserHint` object for use by `TranslationParser.parse()` if the XML
/// document has the expected format.
ParseAnalysis<XmlTranslationParserHint> canParseXml(
  String filePath,
  String contents,
  String rootNodeName,
  Map<String, String> attributes,
) {
  final diagnostics = Diagnostics();
  final xmlParser = XmlParser();
  final xml = xmlParser.parse(contents, filePath);

  if (xml.rootNodes.isEmpty ||
      xml.errors.any((error) => error.level == ParseErrorLevel.ERROR)) {
    for (final e in xml.errors) {
      addParseError(diagnostics, e);
    }
    return CannotParseAnalysis(diagnostics);
  }

  final rootElements = xml.rootNodes
      .where(isNamedElement(rootNodeName))
      .cast<Element>()
      .toList();
  if (rootElements.isEmpty) {
    diagnostics
        .warn('The XML file does not contain a <$rootNodeName> root node.');
    return CannotParseAnalysis(diagnostics);
  }
  final rootElement = rootElements[0];

  for (final attrKey in attributes.keys) {
    final attr =
        rootElement.attrs.where((attr) => attr.name == attrKey).firstOrNull;
    if (attr == null || attr.value != attributes[attrKey]) {
      addParseDiagnostic(
        diagnostics,
        rootElement.sourceSpan,
        'The <$rootNodeName> node does not have the required attribute: '
        '$attrKey="${attributes[attrKey]}".',
        ParseErrorLevel.WARNING,
      );
      return CannotParseAnalysis(diagnostics);
    }
  }

  final errors = <ParseError>[...xml.errors];
  if (rootElements.length > 1) {
    errors.add(
      ParseError(
        xml.rootNodes[1].sourceSpan,
        'Unexpected root node. XLIFF 1.2 files should only have a single <xliff> root node.',
        ParseErrorLevel.WARNING,
      ),
    );
  }

  return CanParseAnalysis<XmlTranslationParserHint>(
    diagnostics,
    XmlTranslationParserHint(rootElement, errors),
  );
}

/// Create a predicate, which can be used by things like `where`, that will match a named XML
/// Element.
///
/// [name] The expected name of the element to match.
bool Function(Node node) isNamedElement(String name) =>
    (Node node) => node is Element && node.name == name;

/// The first child of [element] that is an [Element] called [name], or `null`.
Element? findNamedElement(List<Node> nodes, String name) {
  for (final node in nodes) {
    if (node is Element && node.name == name) return node;
  }
  return null;
}

/// Add an XML parser related message to the given `diagnostics` object.
void addParseDiagnostic(
  Diagnostics diagnostics,
  ParseSourceSpan sourceSpan,
  String message,
  ParseErrorLevel level,
) {
  addParseError(diagnostics, ParseError(sourceSpan, message, level));
}

/// Copy the formatted error message from the given `parseError` object into the given
/// `diagnostics` object.
void addParseError(Diagnostics diagnostics, ParseError parseError) {
  if (parseError.level == ParseErrorLevel.ERROR) {
    diagnostics.error(parseError.toString());
  } else {
    diagnostics.warn(parseError.toString());
  }
}

/// Add the provided `errors` to the `bundle` diagnostics.
void addErrorsToBundle(
    ParsedTranslationBundle bundle, List<ParseError> errors) {
  for (final error in errors) {
    addParseError(bundle.diagnostics, error);
  }
}
