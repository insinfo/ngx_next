// HTML fragment serialization algorithm (`innerHTML` / `outerHTML`),
// https://html.spec.whatwg.org/multipage/parsing.html#serialising-html-fragments,
// ported from parse5 8.0.1 (parse5/dist/serializer/index.js).
//
// Divergence from parse5 (deliberate, following the current specification):
// attribute values also escape `<` and `>` (the 2025 "escape < and > in
// attributes" change, shipped in Chrome 138 and Firefox 140). parse5 8 /
// entities 8 only escape `&`, U+00A0 and `"` in attribute values.
library;

import 'dom.dart';

const Set<String> _voidElements = {
  'area', 'base', 'basefont', 'bgsound', 'br', 'col', 'embed', 'frame', 'hr', 'img', 'input', //
  'keygen', 'link', 'meta', 'param', 'source', 'track', 'wbr',
};

const Set<String> _rawTextParents = {
  'style', 'script', 'xmp', 'iframe', 'noembed', 'noframes', 'plaintext',
};

/// Whether [node] "serializes as void".
bool _isVoid(HtmlNode node) =>
    node is HtmlElement && node.namespaceUri == HtmlNamespace.html && _voidElements.contains(node.localName);

/// `innerHTML` of [node]: the serialization of its children (of its
/// template contents for an HTML `template` element).
String serializeHtmlChildren(HtmlParentNode node, {bool scriptingEnabled = false}) {
  if (_isVoid(node)) return '';
  final out = StringBuffer();
  _writeChildren(out, node, scriptingEnabled);
  return out.toString();
}

/// `outerHTML`-like serialization of [node] itself (the children for a
/// document or document fragment).
String serializeHtmlNode(HtmlNode node, {bool scriptingEnabled = false}) {
  final out = StringBuffer();
  if (node is HtmlElement) {
    _writeStartTag(out, node);
    if (!_isVoid(node)) {
      _writeChildren(out, node, scriptingEnabled);
      _writeEndTag(out, node);
    }
  } else if (node is HtmlParentNode) {
    _writeChildren(out, node, scriptingEnabled);
  } else {
    _writeLeaf(out, node, scriptingEnabled);
  }
  return out.toString();
}

/// The node whose children are serialized for [node]: the template contents
/// of an HTML `template` element, otherwise [node] itself.
HtmlParentNode _container(HtmlParentNode node) => (node is HtmlElement ? node.templateContent : null) ?? node;

/// Serializes the children of [root] without recursion, so the depth of an
/// (untrusted) tree is not bounded by the Dart call stack.
void _writeChildren(StringBuffer out, HtmlParentNode root, bool scriptingEnabled) {
  final open = <HtmlElement>[];
  var node = _container(root).firstChild;
  while (node != null) {
    if (node is HtmlElement) {
      _writeStartTag(out, node);
      if (!_isVoid(node)) {
        final first = _container(node).firstChild;
        if (first != null) {
          open.add(node);
          node = first;
          continue;
        }
        _writeEndTag(out, node);
      }
    } else {
      _writeLeaf(out, node, scriptingEnabled);
    }
    var next = node.nextSibling;
    while (next == null && open.isNotEmpty) {
      final element = open.removeLast();
      _writeEndTag(out, element);
      next = element.nextSibling;
    }
    node = next;
  }
}

void _writeStartTag(StringBuffer out, HtmlElement node) {
  // Elements in the HTML, SVG and MathML namespaces serialize their local
  // name; parser-created elements never have a prefix.
  out
    ..write('<')
    ..write(node.localName);
  for (final a in node.attributes) {
    out
      ..write(' ')
      ..write(_attributeName(a))
      ..write('="');
    _escape(out, a.value, true);
    out.write('"');
  }
  out.write('>');
}

void _writeEndTag(StringBuffer out, HtmlElement node) {
  out
    ..write('</')
    ..write(node.localName)
    ..write('>');
}

void _writeLeaf(StringBuffer out, HtmlNode node, bool scriptingEnabled) {
  if (node is HtmlText) {
    final parent = node.parentNode;
    if (parent is HtmlElement &&
        parent.namespaceUri == HtmlNamespace.html &&
        (_rawTextParents.contains(parent.localName) || (scriptingEnabled && parent.localName == 'noscript'))) {
      out.write(node.data);
    } else {
      _escape(out, node.data, false);
    }
  } else if (node is HtmlComment) {
    out
      ..write('<!--')
      ..write(node.data)
      ..write('-->');
  } else if (node is HtmlProcessingInstruction) {
    out
      ..write('<?')
      ..write(node.target)
      ..write(' ')
      ..write(node.data)
      ..write('?>');
  } else if (node is HtmlDocumentType) {
    out
      ..write('<!DOCTYPE ')
      ..write(node.name)
      ..write('>');
  }
}

/// https://html.spec.whatwg.org/multipage/parsing.html#attribute's-serialized-name
String _attributeName(HtmlAttribute a) {
  final ns = a.namespaceUri;
  if (ns == null) return a.localName;
  if (ns == HtmlNamespace.xml) return 'xml:${a.localName}';
  if (ns == HtmlNamespace.xmlns) return a.localName == 'xmlns' ? 'xmlns' : 'xmlns:${a.localName}';
  if (ns == HtmlNamespace.xlink) return 'xlink:${a.localName}';
  return a.name;
}

/// https://html.spec.whatwg.org/multipage/parsing.html#escapingString
void _escape(StringBuffer out, String s, bool attributeMode) {
  var start = 0;
  for (var i = 0; i < s.length; i++) {
    final String? replacement;
    switch (s.codeUnitAt(i)) {
      case 0x26:
        replacement = '&amp;';
      case 0xA0:
        replacement = '&nbsp;';
      case 0x3C:
        replacement = '&lt;';
      case 0x3E:
        replacement = '&gt;';
      case 0x22:
        replacement = attributeMode ? '&quot;' : null;
      default:
        replacement = null;
    }
    if (replacement != null) {
      if (i > start) out.write(s.substring(start, i));
      out.write(replacement);
      start = i + 1;
    }
  }
  if (start == 0) {
    out.write(s);
  } else if (start < s.length) {
    out.write(s.substring(start));
  }
}
