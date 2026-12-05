// Ported from angular/packages/compiler/src/i18n/message_bundle.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../ml_parser/ast.dart' as html;
import '../ml_parser/html_parser.dart';
import '../ml_parser/html_whitespaces.dart' show WhitespaceVisitor, visitAllWithSiblings;
import '../ml_parser/lexer.dart' show TokenizeOptions;
import '../parse_util.dart';
import 'extractor_merger.dart';
import 'i18n_ast.dart' as i18n;
import 'js_compat.dart';
import 'serializers/serializer.dart';

/// A container for message extracted from the templates.
class MessageBundle {
  MessageBundle(
    this._htmlParser,
    this._implicitTags,
    this._implicitAttrs, [
    this._locale,
    this._preserveWhitespace = true,
  ]);

  final HtmlParser _htmlParser;
  final List<String> _implicitTags;
  final Map<String, List<String>> _implicitAttrs;
  final String? _locale;
  final bool _preserveWhitespace;
  final List<i18n.Message> _messages = <i18n.Message>[];

  List<ParseError> updateFromTemplate(String source, String url) {
    final htmlParserResult =
        _htmlParser.parse(source, url, const TokenizeOptions(tokenizeExpansionForms: true));

    if (htmlParserResult.errors.isNotEmpty) {
      return htmlParserResult.errors;
    }

    // Trim unnecessary whitespace from extracted messages if requested. This
    // makes the messages more durable to trivial whitespace changes without
    // affected message IDs.
    final rootNodes = _preserveWhitespace
        ? htmlParserResult.rootNodes
        : visitAllWithSiblings(
            WhitespaceVisitor(/* preserveSignificantWhitespace */ false),
            htmlParserResult.rootNodes,
          ).cast<html.Node>().toList();

    final i18nParserResult = extractMessages(
      rootNodes,
      _implicitTags,
      _implicitAttrs,
      /* preserveSignificantWhitespace */ _preserveWhitespace,
    );

    if (i18nParserResult.errors.isNotEmpty) {
      return i18nParserResult.errors;
    }

    _messages.addAll(i18nParserResult.messages);
    return <ParseError>[];
  }

  // Return the message in the internal format
  // The public (serialized) format might be different, see the `write` method.
  List<i18n.Message> getMessages() => _messages;

  String write(Serializer serializer, [String Function(String path)? filterSources]) {
    final messages = <String, i18n.Message>{};
    final mapperVisitor = _MapPlaceholderNames();

    // Deduplicate messages based on their ID
    for (final message in _messages) {
      final id = serializer.digest(message);
      final existing = messages[id];
      if (existing == null) {
        messages[id] = message;
      } else {
        existing.sources.addAll(message.sources);
      }
    }

    // Transform placeholder names using the serializer mapping
    final msgList = [
      for (final id in jsObjectKeys(messages))
        _transform(serializer, mapperVisitor, messages[id]!, id, filterSources),
    ];

    return serializer.write(msgList, _locale);
  }

  i18n.Message _transform(
    Serializer serializer,
    _MapPlaceholderNames mapperVisitor,
    i18n.Message src,
    String id,
    String Function(String path)? filterSources,
  ) {
    final mapper = serializer.createNameMapper(src);
    final nodes = mapper != null ? mapperVisitor.convert(src.nodes, mapper) : src.nodes;
    final transformedMessage = i18n.Message(
      nodes,
      <String, i18n.MessagePlaceholder>{},
      <String, i18n.Message>{},
      src.meaning,
      src.description,
      id,
    );
    transformedMessage.sources = src.sources;
    if (filterSources != null) {
      for (final source in transformedMessage.sources) {
        source.filePath = filterSources(source.filePath);
      }
    }
    return transformedMessage;
  }
}

// Transform an i18n AST by renaming the placeholder nodes with the given mapper
class _MapPlaceholderNames extends i18n.CloneVisitor {
  List<i18n.Node> convert(List<i18n.Node> nodes, PlaceholderMapper mapper) =>
      [for (final n in nodes) n.visit(this, mapper)! as i18n.Node];

  @override
  i18n.TagPlaceholder visitTagPlaceholder(i18n.TagPlaceholder ph, [Object? context]) {
    final mapper = context! as PlaceholderMapper;
    final startName = _toPublic(mapper, ph.startName);
    final closeName = ph.closeName.isNotEmpty ? _toPublic(mapper, ph.closeName) : ph.closeName;
    final children = [for (final n in ph.children) n.visit(this, mapper)! as i18n.Node];
    return i18n.TagPlaceholder(ph.tag, ph.attrs, startName, closeName, children, ph.isVoid,
        ph.sourceSpan, ph.startSourceSpan, ph.endSourceSpan);
  }

  @override
  i18n.BlockPlaceholder visitBlockPlaceholder(i18n.BlockPlaceholder ph, [Object? context]) {
    final mapper = context! as PlaceholderMapper;
    final startName = _toPublic(mapper, ph.startName);
    final closeName = ph.closeName.isNotEmpty ? _toPublic(mapper, ph.closeName) : ph.closeName;
    final children = [for (final n in ph.children) n.visit(this, mapper)! as i18n.Node];
    return i18n.BlockPlaceholder(ph.name, ph.parameters, startName, closeName, children,
        ph.sourceSpan, ph.startSourceSpan, ph.endSourceSpan);
  }

  @override
  i18n.Placeholder visitPlaceholder(i18n.Placeholder ph, [Object? context]) =>
      i18n.Placeholder(
          ph.value, _toPublic(context! as PlaceholderMapper, ph.name), ph.sourceSpan);

  @override
  i18n.IcuPlaceholder visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) =>
      i18n.IcuPlaceholder(
          ph.value, _toPublic(context! as PlaceholderMapper, ph.name), ph.sourceSpan);

  /// TS: `mapper.toPublicName(name)!`; a missing mapping would interpolate `undefined`.
  static String _toPublic(PlaceholderMapper mapper, String name) =>
      mapper.toPublicName(name) ?? 'undefined';
}
