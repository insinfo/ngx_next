// Pure-Dart inert-body strategy for the HTML sanitizer, used on the server
// (and on any non-browser platform).
//
// It reproduces Angular's default browser strategy, `DOMParserHelper`
// (packages/core/src/sanitization/inert_body.ts): the dirty HTML is parsed as
// a whole document, `'<body><remove></remove>' + html`, with scripting
// disabled and no doctype (quirks mode), exactly what
// `new DOMParser().parseFromString(html, 'text/html')` does, and the body is
// returned after removing the `<remove>` sentinel. Parsing and serialization
// follow the WHATWG algorithms (html5/parser.dart, html5/serializer.dart),
// so the sanitizer produces the same output as in a browser.
//
// TODO(security): browsers cap the parser's tree depth (Blink: 512 open
// elements; deeper start tags are inserted as siblings) and the cap differs
// between engines; the WHATWG algorithm ported here has none. Output for
// inputs nested deeper than that can therefore differ from a browser's
// (it is still fully sanitized). Decide whether to emulate Blink's cap.
//
// The tree is inert by construction: nothing is fetched or executed. DOM
// clobbering cannot happen (there are no named properties), so the
// clobbering-checked accessors are the plain ones.
import 'html5/dom.dart';
import 'html5/parser.dart';
import 'html5/serializer.dart';
import 'inert_body.dart';

/// [InertBodyHelper] backed by the pure-Dart WHATWG HTML parser.
class Html5InertBodyHelper extends InertBodyHelper<HtmlNode> {
  const Html5InertBodyHelper();

  @override
  HtmlNode? getInertBodyElement(String html) {
    // We add these extra elements to ensure that the rest of the content is parsed as expected
    // e.g. leading whitespace is maintained and tags like `<meta>` do not get hoisted to the
    // `<head>` tag. Note that the `<body>` tag is closed implicitly to prevent unclosed tags
    // in `html` from consuming the otherwise explicit `</body>` tag.
    final body = parseHtmlDocument('<body><remove></remove>$html').body;
    if (body == null) return null;
    body.firstChild?.remove();
    return body;
  }

  @override
  String getInnerHtml(HtmlNode element) => serializeHtmlChildren(element as HtmlParentNode);

  @override
  HtmlNode? getTemplateContent(HtmlNode node) => node is HtmlElement ? node.templateContent : null;

  @override
  void removeAllChildren(HtmlNode parent) => (parent as HtmlParentNode).removeAllChildren();

  @override
  HtmlNode? firstChild(HtmlNode node) => node is HtmlParentNode ? node.firstChild : null;

  @override
  HtmlNode? getFirstChild(HtmlNode node) => node is HtmlParentNode ? node.firstChild : null;

  @override
  HtmlNode? getNextSibling(HtmlNode node) => node.nextSibling;

  @override
  int nodeType(HtmlNode node) => node.nodeType;

  @override
  String getNodeName(HtmlNode node) => node.nodeName;

  @override
  String nodeValue(HtmlNode node) => node.nodeValue ?? '';

  @override
  int attributeCount(HtmlNode element) => (element as HtmlElement).attributes.length;

  @override
  String attributeName(HtmlNode element, int index) => (element as HtmlElement).attributes[index].name;

  @override
  String attributeValue(HtmlNode element, int index) => (element as HtmlElement).attributes[index].value;

  @override
  String? getAttribute(HtmlNode element, String name) => (element as HtmlElement).getAttribute(name);
}
