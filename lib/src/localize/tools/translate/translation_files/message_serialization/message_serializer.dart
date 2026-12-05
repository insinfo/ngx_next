// Ported from angular/packages/localize/tools/src/translate/translation_files/message_serialization/message_serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../../compiler/ml_parser/ast.dart';
import '../../../../../compiler/parse_util.dart';
import '../base_visitor.dart';
import '../translation_parsers/translation_utils.dart';
import 'message_renderer.dart';

/// Configuration of the `<x>`/`<ph>` placeholder element of a [MessageSerializerConfig].
class PlaceholderConfig {
  const PlaceholderConfig({
    required this.elementName,
    required this.nameAttribute,
    this.bodyAttribute,
  });

  final String elementName;
  final String nameAttribute;
  final String? bodyAttribute;
}

/// Configuration of the `<pc>` placeholder container element of a [MessageSerializerConfig].
class PlaceholderContainerConfig {
  const PlaceholderContainerConfig({
    required this.elementName,
    required this.startAttribute,
    required this.endAttribute,
  });

  final String elementName;
  final String startAttribute;
  final String endAttribute;
}

/// Describes which elements of a translation message are inline elements, placeholders and
/// placeholder containers.
class MessageSerializerConfig {
  const MessageSerializerConfig({
    required this.inlineElements,
    this.placeholder,
    this.placeholderContainer,
  });

  final List<String> inlineElements;
  final PlaceholderConfig? placeholder;
  final PlaceholderContainerConfig? placeholderContainer;
}

/// This visitor will walk over a set of XML nodes, which represent an i18n message, and serialize
/// them into a message object of type [T].
/// The type of the serialized message is controlled by the [MessageRenderer].
class MessageSerializer<T> extends BaseVisitor {
  MessageSerializer(this._renderer, this._config);

  final MessageRenderer<T> _renderer;
  final MessageSerializerConfig _config;

  T serialize(List<Node> nodes) {
    _renderer.startRender();
    visitAll(this, nodes);
    _renderer.endRender();
    return _renderer.message;
  }

  @override
  Object? visitElement(Element element, Object? context) {
    final placeholder = _config.placeholder;
    final placeholderContainer = _config.placeholderContainer;
    if (placeholder != null && element.name == placeholder.elementName) {
      final name = getAttrOrThrow(element, placeholder.nameAttribute);
      final bodyAttribute = placeholder.bodyAttribute;
      final body = bodyAttribute != null && bodyAttribute.isNotEmpty
          ? getAttribute(element, bodyAttribute)
          : null;
      visitPlaceholder(name, body);
    } else if (placeholderContainer != null &&
        element.name == placeholderContainer.elementName) {
      final start =
          getAttrOrThrow(element, placeholderContainer.startAttribute);
      final end = getAttrOrThrow(element, placeholderContainer.endAttribute);
      visitPlaceholderContainer(start, element.children, end);
    } else if (_config.inlineElements.contains(element.name)) {
      visitAll(this, element.children);
    } else {
      throw ParseError(element.sourceSpan, 'Invalid element found in message.');
    }
    return null;
  }

  @override
  Object? visitText(Text text, Object? context) {
    _renderer.text(text.value);
    return null;
  }

  @override
  Object? visitExpansion(Expansion expansion, Object? context) {
    _renderer.startIcu();
    _renderer.text('${expansion.switchValue}, ${expansion.type},');
    visitAll(this, expansion.cases);
    _renderer.endIcu();
    return null;
  }

  @override
  Object? visitExpansionCase(ExpansionCase expansionCase, Object? context) {
    _renderer.text(' ${expansionCase.value} {');
    _renderer.startContainer();
    visitAll(this, expansionCase.expression);
    _renderer.closeContainer();
    _renderer.text('}');
    return null;
  }

  void visitContainedNodes(List<Node> nodes) {
    _renderer.startContainer();
    visitAll(this, nodes);
    _renderer.closeContainer();
  }

  void visitPlaceholder(String name, String? body) {
    _renderer.placeholder(name, body);
  }

  void visitPlaceholderContainer(
      String startName, List<Node> children, String closeName) {
    _renderer.startPlaceholder(startName);
    visitContainedNodes(children);
    _renderer.closePlaceholder(closeName);
  }
}
