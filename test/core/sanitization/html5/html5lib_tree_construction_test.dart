// Runs the html5lib-tests tree-construction corpus
// (https://github.com/html5lib/html5lib-tests, MIT License, Copyright (c)
// 2006-2013 James Graham, Geoffrey Sneddon, and other contributors) against
// the pure-Dart WHATWG parser used as the server inert-body strategy of the
// HTML sanitizer.
//
// testdata/html5lib_tree_construction.json was packed from the per-case
// split of the html5lib-tests tree-construction `.dat` suites used by
// swc_html_parser (`<suite>_dat.<n>[.fragment_<ctx>][.script_on].html` +
// `.dom.rust-debug`), i.e. `#data`, `#document-fragment`, `#script-on` and
// `#document`. JSON (ASCII, `\u` escapes) keeps NUL/CR in `data` intact;
// the CRLF line endings of the expected trees were normalised to LF. Each
// entry is `{id, data, context, scripting, document}`; `context` is the
// fragment parsing context ("td", "svg path", ...) or null for a document
// parse.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/core/sanitization/html5/dom.dart';
import 'package:ngx_next/src/core/sanitization/html5/parser.dart';
import 'package:test/test.dart';

/// Suites whose expectations depend on executing the `<script>` elements
/// (DOM mutation / `document.write` during parsing). The inert-body parser
/// never runs scripts, so these 4 cases are skipped:
/// scripted_adoption01.dat#0, scripted_ark.dat#0, scripted_webkit01.dat#0,
/// scripted_webkit01.dat#1.
const Set<String> _scriptedSuites = {'scripted_adoption01', 'scripted_ark', 'scripted_webkit01'};

void main() {
  final file = File('test/core/sanitization/html5/testdata/html5lib_tree_construction.json');
  final cases = (jsonDecode(file.readAsStringSync()) as List).cast<Map<String, Object?>>();

  group('html5lib tree construction', () {
    for (final c in cases) {
      final id = c['id']! as String;
      final suite = id.substring(0, id.indexOf('.dat#'));
      final skip = _scriptedSuites.contains(suite) ? 'requires script execution' : null;
      test(id, skip: skip, () {
        final data = c['data']! as String;
        final context = c['context'] as String?;
        final scripting = c['scripting']! as bool;
        final expected = c['document']! as String;
        final String actual;
        if (context == null) {
          actual = dumpHtml5libTree(parseHtmlDocument(data, scriptingEnabled: scripting));
        } else {
          final space = context.indexOf(' ');
          final HtmlElement element;
          if (space < 0) {
            element = HtmlElement(context);
          } else {
            final prefix = context.substring(0, space);
            final ns = prefix == 'svg' ? HtmlNamespace.svg : HtmlNamespace.mathml;
            element = HtmlElement(context.substring(space + 1), ns);
          }
          actual = dumpHtml5libTree(parseHtmlFragment(data, element, scriptingEnabled: scripting));
        }
        expect(actual, expected, reason: 'input: ${jsonEncode(data)}');
      });
    }
  });
}

/// Dumps [root]'s children in the html5lib-tests `#document` format.
String dumpHtml5libTree(HtmlParentNode root) {
  final out = StringBuffer();
  void line(int indent, String content) {
    out
      ..write('| ')
      ..write(' ' * indent)
      ..write(content)
      ..write('\n');
  }

  void dump(HtmlParentNode parent, int indent) {
    for (var n = parent.firstChild; n != null; n = n.nextSibling) {
      if (n is HtmlElement) {
        final ns = n.namespaceUri;
        final prefix = ns == HtmlNamespace.svg ? 'svg ' : (ns == HtmlNamespace.mathml ? 'math ' : '');
        line(indent, '<$prefix${n.localName}>');
        final attrs = [
          for (final a in n.attributes) (_attrDisplayName(a), a.value),
        ]..sort((x, y) => x.$1.compareTo(y.$1));
        for (final a in attrs) {
          line(indent + 2, '${a.$1}="${a.$2}"');
        }
        final content = n.templateContent;
        if (content != null) {
          line(indent + 2, 'content');
          dump(content, indent + 4);
        } else {
          dump(n, indent + 2);
        }
      } else if (n is HtmlText) {
        line(indent, '"${n.data}"');
      } else if (n is HtmlComment) {
        line(indent, '<!-- ${n.data} -->');
      } else if (n is HtmlDocumentType) {
        if (n.publicId.isNotEmpty || n.systemId.isNotEmpty) {
          line(indent, '<!DOCTYPE ${n.name} "${n.publicId}" "${n.systemId}">');
        } else {
          line(indent, '<!DOCTYPE ${n.name}>');
        }
      }
    }
  }

  dump(root, 0);
  return out.toString();
}

String _attrDisplayName(HtmlAttribute a) {
  final ns = a.namespaceUri;
  if (ns == null) return a.localName;
  final prefix = switch (ns) {
    HtmlNamespace.xlink => 'xlink',
    HtmlNamespace.xml => 'xml',
    HtmlNamespace.xmlns => 'xmlns',
    _ => a.prefix ?? '',
  };
  return '$prefix ${a.localName}';
}
