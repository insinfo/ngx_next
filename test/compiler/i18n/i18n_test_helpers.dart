// Helpers shared by the i18n specs (ported from the exported helpers of
// angular/packages/compiler/test/i18n/i18n_parser_spec.ts).

import 'package:ngx_next/src/compiler/i18n/digest.dart';
import 'package:ngx_next/src/compiler/i18n/extractor_merger.dart';
import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart';
import 'package:ngx_next/src/compiler/i18n/js_compat.dart';
import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/html_tags.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';

/// `[serializedNodes, meaning, description, id]` per extracted message.
List<List<Object>> humanizeMessages(
  String html, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
  bool preserveSignificantWhitespace = true,
]) {
  return [
    for (final message
        in extractTestMessages(html, implicitTags, implicitAttrs, preserveSignificantWhitespace))
      [serializeNodes(message.nodes), message.meaning, message.description, message.id],
  ];
}

List<String> humanizePlaceholders(
  String html, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
  bool preserveSignificantWhitespace = true,
]) {
  return [
    for (final msg
        in extractTestMessages(html, implicitTags, implicitAttrs, preserveSignificantWhitespace))
      jsObjectKeys(msg.placeholders)
          .map((name) => '$name=${msg.placeholders[name]!.text}')
          .join(', '),
  ];
}

List<String> humanizePlaceholdersToMessage(
  String html, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
  bool preserveSignificantWhitespace = true,
]) {
  return [
    for (final msg
        in extractTestMessages(html, implicitTags, implicitAttrs, preserveSignificantWhitespace))
      jsObjectKeys(msg.placeholderToMessage)
          .map((k) => '$k=${digest(msg.placeholderToMessage[k]!)}')
          .join(', '),
  ];
}

List<Message> extractTestMessages(
  String html, [
  List<String> implicitTags = const [],
  Map<String, List<String>> implicitAttrs = const {},
  bool preserveSignificantWhitespace = true,
]) {
  final htmlParser = HtmlParser();
  final parseResult = htmlParser.parse(
      html, 'extractor spec', const TokenizeOptions(tokenizeExpansionForms: true));
  if (parseResult.errors.length > 1) {
    throw StateError('unexpected parse errors: ${parseResult.errors.join('\n')}');
  }

  return extractMessages(
    parseResult.rootNodes,
    implicitTags,
    implicitAttrs,
    preserveSignificantWhitespace,
  ).messages;
}

// ---------------------------------------------------------------------------------------------
// Ported from angular/packages/compiler/test/ml_parser/util/util.ts (`serializeNodes` of html AST)
// ---------------------------------------------------------------------------------------------

class _HtmlSerializerVisitor extends html.Visitor {
  @override
  String visitElement(html.Element element, Object? context) {
    final attrs = _visitAll(element.attrs, ' ', ' ');

    if (getHtmlTagDefinition(element.name).isVoid) {
      return '<${element.name}$attrs/>';
    }

    return '<${element.name}$attrs>${_visitAll(element.children)}</${element.name}>';
  }

  @override
  String visitAttribute(html.Attribute attribute, Object? context) =>
      '${attribute.name}="${attribute.value}"';

  @override
  String visitText(html.Text text, Object? context) => text.value;

  @override
  String visitComment(html.Comment comment, Object? context) => '<!--${comment.value}-->';

  @override
  String visitExpansion(html.Expansion expansion, Object? context) =>
      '{${expansion.switchValue}, ${expansion.type},${_visitAll(expansion.cases)}}';

  @override
  String visitExpansionCase(html.ExpansionCase expansionCase, Object? context) =>
      ' ${expansionCase.value} {${_visitAll(expansionCase.expression)}}';

  @override
  String visitBlock(html.Block block, Object? context) {
    final params =
        block.parameters.isEmpty ? ' ' : ' (${_visitAll(block.parameters, ';', ' ')}) ';
    return '@${block.name}$params{${_visitAll(block.children)}}';
  }

  @override
  String visitBlockParameter(html.BlockParameter parameter, Object? context) =>
      parameter.expression;

  @override
  String visitLetDeclaration(html.LetDeclaration decl, Object? context) =>
      '@let ${decl.name} = ${decl.value};';

  String _visitAll(List<html.Node> nodes, [String separator = '', String prefix = '']) =>
      nodes.isNotEmpty ? prefix + nodes.map((a) => a.visit(this, null)).join(separator) : '';
}

final _HtmlSerializerVisitor _htmlSerializer = _HtmlSerializerVisitor();

/// Serializes html AST nodes (test helper).
List<String> serializeHtmlNodes(List<html.Node> nodes) =>
    [for (final node in nodes) node.visit(_htmlSerializer, null)! as String];
