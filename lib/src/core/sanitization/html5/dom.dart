// Minimal, inert DOM produced by the pure-Dart WHATWG HTML parser
// (html5/parser.dart). It is what the server (and any non-browser platform)
// uses as the "inert body" of the HTML sanitizer, in place of the browser's
// `DOMParser` document (Angular: packages/core/src/sanitization/inert_body.ts).
//
// The model only carries what the HTML tree-construction algorithm, the
// HTML fragment serialization algorithm (`innerHTML`) and the sanitizer need:
// doubly linked siblings (O(1) `nextSibling`/`previousSibling`, insertion and
// removal), namespaced elements and attributes, and template contents.
// Nothing here ever executes script or fetches resources: the tree is inert by
// construction.
library;

/// Namespace URIs used by the HTML parser (https://infra.spec.whatwg.org/#namespaces).
abstract final class HtmlNamespace {
  static const String html = 'http://www.w3.org/1999/xhtml';
  static const String svg = 'http://www.w3.org/2000/svg';
  static const String mathml = 'http://www.w3.org/1998/Math/MathML';
  static const String xlink = 'http://www.w3.org/1999/xlink';
  static const String xml = 'http://www.w3.org/XML/1998/namespace';
  static const String xmlns = 'http://www.w3.org/2000/xmlns/';
}

/// DOM `Node.nodeType` values.
abstract final class HtmlNodeType {
  static const int element = 1;
  static const int text = 3;
  static const int processingInstruction = 7;
  static const int comment = 8;
  static const int document = 9;
  static const int documentType = 10;
  static const int documentFragment = 11;
}

/// Document compatibility mode (https://dom.spec.whatwg.org/#concept-document-mode).
enum HtmlQuirksMode { noQuirks, quirks, limitedQuirks }

abstract class HtmlNode {
  HtmlParentNode? parentNode;
  HtmlNode? previousSibling;
  HtmlNode? nextSibling;

  int get nodeType;

  /// DOM `Node.nodeName`.
  String get nodeName;

  /// DOM `Node.nodeValue` (the data of text, comments and processing instructions, null otherwise).
  String? get nodeValue => null;

  /// Detaches this node from its parent (DOM `ChildNode.remove()`).
  void remove() => parentNode?.removeChild(this);
}

abstract class HtmlParentNode extends HtmlNode {
  HtmlNode? firstChild;
  HtmlNode? lastChild;

  bool get hasChildNodes => firstChild != null;

  /// Appends [node], detaching it from its current parent first.
  void appendChild(HtmlNode node) {
    node.parentNode?.removeChild(node);
    node.parentNode = this;
    final last = lastChild;
    node.previousSibling = last;
    node.nextSibling = null;
    if (last == null) {
      firstChild = node;
    } else {
      last.nextSibling = node;
    }
    lastChild = node;
  }

  /// Inserts [node] before [ref] (appends when [ref] is null).
  void insertBefore(HtmlNode node, HtmlNode? ref) {
    if (ref == null) {
      appendChild(node);
      return;
    }
    if (!identical(ref.parentNode, this)) {
      throw StateError('insertBefore: the reference node is not a child of this node.');
    }
    if (identical(node, ref)) return;
    node.parentNode?.removeChild(node);
    node.parentNode = this;
    final prev = ref.previousSibling;
    node.previousSibling = prev;
    node.nextSibling = ref;
    ref.previousSibling = node;
    if (prev == null) {
      firstChild = node;
    } else {
      prev.nextSibling = node;
    }
  }

  void removeChild(HtmlNode node) {
    if (!identical(node.parentNode, this)) {
      throw StateError('removeChild: the node is not a child of this node.');
    }
    final prev = node.previousSibling;
    final next = node.nextSibling;
    if (prev == null) {
      firstChild = next;
    } else {
      prev.nextSibling = next;
    }
    if (next == null) {
      lastChild = prev;
    } else {
      next.previousSibling = prev;
    }
    node
      ..parentNode = null
      ..previousSibling = null
      ..nextSibling = null;
  }

  /// Detaches all children.
  void removeAllChildren() {
    var c = firstChild;
    while (c != null) {
      final next = c.nextSibling;
      c
        ..parentNode = null
        ..previousSibling = null
        ..nextSibling = null;
      c = next;
    }
    firstChild = null;
    lastChild = null;
  }

  /// Moves all children of this node to the end of [target], in order.
  void moveChildrenTo(HtmlParentNode target) {
    var c = firstChild;
    while (c != null) {
      final next = c.nextSibling;
      target.appendChild(c);
      c = next;
    }
  }
}

class HtmlDocument extends HtmlParentNode {
  HtmlQuirksMode mode = HtmlQuirksMode.noQuirks;

  @override
  int get nodeType => HtmlNodeType.document;
  @override
  String get nodeName => '#document';

  /// The document element (first element child), if any.
  HtmlElement? get documentElement {
    for (var c = firstChild; c != null; c = c.nextSibling) {
      if (c is HtmlElement) return c;
    }
    return null;
  }

  /// DOM `Document.body`: the first child of the `html` document element
  /// that is a `body` or `frameset` element.
  HtmlElement? get body {
    final html = documentElement;
    if (html == null || !html.isHtml('html')) return null;
    for (var c = html.firstChild; c != null; c = c.nextSibling) {
      if (c is HtmlElement && (c.isHtml('body') || c.isHtml('frameset'))) return c;
    }
    return null;
  }
}

class HtmlDocumentFragment extends HtmlParentNode {
  @override
  int get nodeType => HtmlNodeType.documentFragment;
  @override
  String get nodeName => '#document-fragment';
}

class HtmlDocumentType extends HtmlNode {
  HtmlDocumentType(this.name, this.publicId, this.systemId);

  final String name;
  final String publicId;
  final String systemId;

  @override
  int get nodeType => HtmlNodeType.documentType;
  @override
  String get nodeName => name;
}

/// An attribute. Attributes created by the HTML parser have no namespace,
/// except the adjusted foreign attributes (`xlink:*`, `xml:*`, `xmlns*`) of
/// SVG and MathML elements.
class HtmlAttribute {
  HtmlAttribute(this.localName, this.value, {this.prefix, this.namespaceUri});

  final String? prefix;
  final String localName;
  final String? namespaceUri;
  String value;

  /// DOM `Attr.name` (the qualified name).
  String get name => prefix == null ? localName : '$prefix:$localName';
}

class HtmlElement extends HtmlParentNode {
  HtmlElement(this.localName, [this.namespaceUri = HtmlNamespace.html, List<HtmlAttribute>? attributes])
      : attributes = attributes ?? <HtmlAttribute>[] {
    if (namespaceUri == HtmlNamespace.html && localName == 'template') {
      templateContent = HtmlDocumentFragment();
    }
  }

  final String localName;
  final String namespaceUri;

  /// Attributes in insertion (source) order.
  final List<HtmlAttribute> attributes;

  /// The position in the stack of open elements of the parser, or -1.
  int stackIndex = -1;

  /// The template contents (DOM `HTMLTemplateElement.content`); non-null
  /// exactly for HTML `template` elements.
  HtmlDocumentFragment? templateContent;

  @override
  int get nodeType => HtmlNodeType.element;

  /// DOM `Element.tagName`: the qualified name, ASCII upper-cased for
  /// elements in the HTML namespace (parser-created elements have no prefix).
  String get tagName => namespaceUri == HtmlNamespace.html ? asciiUpperCase(localName) : localName;

  @override
  String get nodeName => tagName;

  bool get isHtmlElement => namespaceUri == HtmlNamespace.html;

  /// True for the HTML element [name] (an already lower-cased local name).
  bool isHtml(String name) => namespaceUri == HtmlNamespace.html && localName == name;

  /// DOM `Element.getAttribute(qualifiedName)`: the first attribute whose
  /// qualified name matches; for HTML elements [qualifiedName] is ASCII
  /// lower-cased first.
  String? getAttribute(String qualifiedName) {
    final name = namespaceUri == HtmlNamespace.html ? asciiLowerCase(qualifiedName) : qualifiedName;
    for (final a in attributes) {
      if (a.name == name) return a.value;
    }
    return null;
  }

  bool hasAttribute(String qualifiedName) => getAttribute(qualifiedName) != null;
}

class HtmlText extends HtmlNode {
  HtmlText(this.data);
  String data;

  @override
  int get nodeType => HtmlNodeType.text;
  @override
  String get nodeName => '#text';
  @override
  String? get nodeValue => data;
}

class HtmlComment extends HtmlNode {
  HtmlComment(this.data);
  String data;

  @override
  int get nodeType => HtmlNodeType.comment;
  @override
  String get nodeName => '#comment';
  @override
  String? get nodeValue => data;
}

class HtmlProcessingInstruction extends HtmlNode {
  HtmlProcessingInstruction(this.target, this.data);
  final String target;
  String data;

  @override
  int get nodeType => HtmlNodeType.processingInstruction;
  @override
  String get nodeName => target;
  @override
  String? get nodeValue => data;
}

/// ASCII lower-case (https://infra.spec.whatwg.org/#ascii-lowercase).
String asciiLowerCase(String s) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5A) {
      final units = s.codeUnits.toList(growable: false);
      for (var j = i; j < units.length; j++) {
        final u = units[j];
        if (u >= 0x41 && u <= 0x5A) units[j] = u + 0x20;
      }
      return String.fromCharCodes(units);
    }
  }
  return s;
}

/// ASCII upper-case (https://infra.spec.whatwg.org/#ascii-uppercase).
String asciiUpperCase(String s) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= 0x61 && c <= 0x7A) {
      final units = s.codeUnits.toList(growable: false);
      for (var j = i; j < units.length; j++) {
        final u = units[j];
        if (u >= 0x61 && u <= 0x7A) units[j] = u - 0x20;
      }
      return String.fromCharCodes(units);
    }
  }
  return s;
}
