// Parses an HTML shell (index.html) into the SSR DOM using the ported
// Angular markup parser (Angular uses Domino for this).
import '../../compiler/ml_parser/ml_parser.dart' as ml;
import 'dom.dart';

final RegExp _doctype = RegExp(r'^\s*<!doctype[^>]*>', caseSensitive: false);

/// Parses [html] into an [SDocument]. Throws [FormatException] on errors.
SDocument parseDocument(String html, {String url = 'index.html'}) {
  final doc = SDocument();
  final m = _doctype.firstMatch(html);
  doc.doctype = m == null ? '' : m.group(0)!.trim();
  final result = ml.HtmlParser().parse(
    html,
    url,
    const ml.TokenizeOptions(tokenizeExpansionForms: false, tokenizeBlocks: false, tokenizeLet: false),
  );
  if (result.errors.isNotEmpty) {
    throw FormatException('Invalid HTML document $url: ${result.errors.join('\n')}');
  }
  for (final n in result.rootNodes) {
    final converted = _convert(n);
    if (converted != null) doc.appendChild(converted);
  }
  // Normalize to <html><head/><body/></html>.
  doc.head;
  doc.body;
  return doc;
}

SNode? _convert(ml.Node node) {
  if (node is ml.Element) {
    final (ns, name) = _split(node.name);
    final el = SElement(name, ns);
    for (final a in node.attrs) {
      final (ans, aname) = _split(a.name);
      el.setAttribute(ans == null ? aname : '$ans:$aname', a.value);
    }
    for (final c in node.children) {
      final cc = _convert(c);
      if (cc != null) el.appendChild(cc);
    }
    return el;
  }
  if (node is ml.Text) {
    // Skip whitespace-only text between <html>/<head>/<body> structure.
    return SText(node.value);
  }
  if (node is ml.Comment) return SComment(node.value ?? '');
  return null;
}

(String?, String) _split(String name) {
  final parts = ml.splitNsName(name);
  return (parts.$1, parts.$2);
}
