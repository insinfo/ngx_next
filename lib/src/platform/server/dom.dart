/// A tiny, fast, allocation-light DOM used for server-side rendering.
///
/// Angular's platform-server uses Domino (a full JS DOM). We only need what
/// compiled templates and the SEO services touch, which keeps SSR memory low.
library;

abstract class SNode {
  SParentNode? parent;

  int get nodeType;
  String get nodeName;

  SNode? get nextSibling {
    final p = parent;
    if (p == null) return null;
    final i = p.children.indexOf(this);
    return i + 1 < p.children.length ? p.children[i + 1] : null;
  }

  String get textContent;

  void remove() => parent?.removeChild(this);

  void writeHtml(StringBuffer out);

  String get outerHtml {
    final b = StringBuffer();
    writeHtml(b);
    return b.toString();
  }
}

abstract class SParentNode extends SNode {
  final List<SNode> children = [];

  void appendChild(SNode child) {
    child.parent?.removeChild(child);
    child.parent = this;
    children.add(child);
  }

  void insertBefore(SNode child, SNode? ref) {
    if (ref == null) return appendChild(child);
    child.parent?.removeChild(child);
    final i = children.indexOf(ref);
    if (i < 0) throw StateError('insertBefore: reference node is not a child');
    child.parent = this;
    children.insert(i, child);
  }

  void removeChild(SNode child) {
    if (children.remove(child)) child.parent = null;
  }

  void clear() {
    for (final c in children) {
      c.parent = null;
    }
    children.clear();
  }

  @override
  String get textContent {
    final b = StringBuffer();
    for (final c in children) {
      if (c is! SComment) b.write(c.textContent);
    }
    return b.toString();
  }

  Iterable<SElement> get descendants sync* {
    for (final c in children) {
      if (c is SElement) {
        yield c;
        yield* c.descendants;
      }
    }
  }

  /// Supports simple selectors: `tag`, `#id`, `.class`, `[attr]`,
  /// `[attr=value]` and compound forms like `meta[name="description"]`.
  SElement? querySelector(String selector) {
    final s = SimpleSelector.parse(selector);
    for (final e in descendants) {
      if (s.matches(e)) return e;
    }
    return null;
  }

  List<SElement> querySelectorAll(String selector) {
    final s = SimpleSelector.parse(selector);
    return [for (final e in descendants) if (s.matches(e)) e];
  }

  void writeChildren(StringBuffer out) {
    for (final c in children) {
      c.writeHtml(out);
    }
  }
}

class SDocument extends SParentNode {
  @override
  int get nodeType => 9;
  @override
  String get nodeName => '#document';

  String doctype = '<!DOCTYPE html>';

  SElement? get documentElement {
    for (final c in children) {
      if (c is SElement) return c;
    }
    return null;
  }

  SElement get head => _ensure('head');
  SElement get body => _ensure('body');

  SElement _ensure(String name) {
    final html = documentElement ?? (SElement('html')..parent = null);
    if (html.parent == null) appendChild(html);
    for (final c in html.children) {
      if (c is SElement && c.tagName == name) return c;
    }
    final el = SElement(name);
    if (name == 'head') {
      html.insertBefore(el, html.children.isEmpty ? null : html.children.first);
    } else {
      html.appendChild(el);
    }
    return el;
  }

  String get title => querySelector('title')?.textContent ?? '';

  set title(String value) {
    var t = head.querySelector('title');
    if (t == null) {
      t = SElement('title');
      head.appendChild(t);
    }
    t
      ..clear()
      ..appendChild(SText(value));
  }

  @override
  void writeHtml(StringBuffer out) {
    if (doctype.isNotEmpty) out.write(doctype);
    writeChildren(out);
  }

  String serialize() => outerHtml;
}

class SElement extends SParentNode {
  SElement(this.tagName, [this.namespace]);

  final String tagName;
  final String? namespace;

  /// Insertion-ordered attributes.
  final Map<String, String> attributes = {};

  /// Values of IDL properties that have no attribute reflection.
  final Map<String, Object?> properties = {};

  /// The shadow root attached with [attachShadow], if any.
  SShadowRoot? shadowRoot;

  /// Attaches an open shadow root (`element.attachShadow({mode: 'open'})`).
  SShadowRoot attachShadow() {
    if (shadowRoot != null) {
      throw StateError('NotSupportedError: Unable to attach a shadow root to <$tagName>: it already hosts one.');
    }
    return shadowRoot = SShadowRoot(this);
  }

  @override
  int get nodeType => 1;
  @override
  String get nodeName => tagName.toUpperCase();

  // Per the DOM's `setAttribute` and `getAttribute`, names on elements in
  // the HTML namespace are ASCII-lowercased (as browsers and domino do:
  // `<a routerLink>` serializes as `routerlink`); foreign elements (SVG's
  // `viewBox`) keep their case.
  String? getAttribute(String name) => attributes[_attributeName(name)];
  bool hasAttribute(String name) => attributes.containsKey(_attributeName(name));
  void setAttribute(String name, String value) => attributes[_attributeName(name)] = value;
  void removeAttribute(String name) => attributes.remove(_attributeName(name));

  String _attributeName(String name) => namespace == null ? asciiLowerCase(name) : name;

  String get id => attributes['id'] ?? '';

  List<String> get classList {
    final c = attributes['class'];
    if (c == null || c.isEmpty) return [];
    return c.split(' ').where((s) => s.isNotEmpty).toList();
  }

  void addClass(String name) {
    final list = classList;
    if (!list.contains(name)) {
      list.add(name);
      attributes['class'] = list.join(' ');
    }
  }

  void removeClass(String name) {
    final list = classList..remove(name);
    if (list.isEmpty) {
      attributes.remove('class');
    } else {
      attributes['class'] = list.join(' ');
    }
  }

  Map<String, String> get _styles {
    final s = attributes['style'];
    final m = <String, String>{};
    if (s == null) return m;
    for (final decl in s.split(';')) {
      final i = decl.indexOf(':');
      if (i > 0) m[decl.substring(0, i).trim()] = decl.substring(i + 1).trim();
    }
    return m;
  }

  /// Value of inline style [name] (dash-case), or null when not set.
  String? getStyle(String name) => _styles[name];

  void setStyle(String name, String value) {
    final m = _styles..[name] = value;
    attributes['style'] = m.entries.map((e) => '${e.key}: ${e.value};').join(' ');
  }

  void removeStyle(String name) {
    final m = _styles..remove(name);
    if (m.isEmpty) {
      attributes.remove('style');
    } else {
      attributes['style'] = m.entries.map((e) => '${e.key}: ${e.value};').join(' ');
    }
  }

  /// Raw HTML inserted through `[innerHTML]`; written verbatim (it must be
  /// sanitized beforehand by the sanitizer).
  String? innerHtml;

  @override
  String get textContent => innerHtml != null ? _stripTags(innerHtml!) : super.textContent;

  @override
  void writeHtml(StringBuffer out) {
    out
      ..write('<')
      ..write(tagName);
    attributes.forEach((k, v) {
      out
        ..write(' ')
        ..write(k);
      out
        ..write('="')
        ..write(escapeAttribute(v))
        ..write('"');
    });
    out.write('>');
    if (voidElements.contains(tagName)) return;
    shadowRoot?.writeHtml(out);
    if (innerHtml != null) {
      out.write(innerHtml);
    } else if (rawTextElements.contains(tagName)) {
      for (final c in children) {
        out.write(c.textContent);
      }
    } else {
      writeChildren(out);
    }
    out
      ..write('</')
      ..write(tagName)
      ..write('>');
  }
}

/// An open shadow root of [host], serialized as a declarative shadow root
/// (`<template shadowrootmode="open">`) at the start of the host's content.
class SShadowRoot extends SParentNode {
  SShadowRoot(this.host);

  final SElement host;

  @override
  int get nodeType => 11;
  @override
  String get nodeName => '#document-fragment';

  @override
  void writeHtml(StringBuffer out) {
    out.write('<template shadowrootmode="open">');
    writeChildren(out);
    out.write('</template>');
  }
}

class SText extends SNode {
  SText(this.data);
  String data;

  @override
  int get nodeType => 3;
  @override
  String get nodeName => '#text';
  @override
  String get textContent => data;

  @override
  void writeHtml(StringBuffer out) => out.write(escapeText(data));
}

class SComment extends SNode {
  SComment(this.data);
  String data;

  @override
  int get nodeType => 8;
  @override
  String get nodeName => '#comment';
  @override
  String get textContent => '';

  @override
  void writeHtml(StringBuffer out) {
    out
      ..write('<!--')
      ..write(data.replaceAll('--', '- -'))
      ..write('-->');
  }
}

/// Raw HTML chunk (used when loading an index.html shell we do not need to model).
class SRaw extends SNode {
  SRaw(this.html);
  final String html;
  @override
  int get nodeType => 3;
  @override
  String get nodeName => '#raw';
  @override
  String get textContent => _stripTags(html);
  @override
  void writeHtml(StringBuffer out) => out.write(html);
}

const Set<String> voidElements = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', //
  'source', 'track', 'wbr', 'param', 'keygen',
};

const Set<String> rawTextElements = {'script', 'style', 'xmp', 'iframe', 'noembed', 'noframes', 'plaintext'};

String escapeText(String s) {
  if (!_needsEscape(s, false)) return s;
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x26:
        b.write('&amp;');
      case 0x3C:
        b.write('&lt;');
      case 0x3E:
        b.write('&gt;');
      case 0xA0:
        b.write('&nbsp;');
      default:
        b.writeCharCode(c);
    }
  }
  return b.toString();
}

String escapeAttribute(String s) {
  if (!_needsEscape(s, true)) return s;
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x26:
        b.write('&amp;');
      case 0x22:
        b.write('&quot;');
      case 0xA0:
        b.write('&nbsp;');
      default:
        b.writeCharCode(c);
    }
  }
  return b.toString();
}

bool _needsEscape(String s, bool attr) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c == 0x26 || c == 0xA0) return true;
    if (attr ? c == 0x22 : (c == 0x3C || c == 0x3E)) return true;
  }
  return false;
}

String _stripTags(String html) => html.replaceAll(RegExp(r'<[^>]*>'), '');

/// Compound simple selector: `tag#id.cls[attr="v"]` (no combinators).
class SimpleSelector {
  SimpleSelector(this.tag, this.id, this.classes, this.attrs);

  final String? tag;
  final String? id;
  final List<String> classes;
  final Map<String, String?> attrs;

  static final RegExp _part = RegExp(r'''([#.]?[\w-]+)|\[\s*([\w:-]+)\s*(?:=\s*(?:"([^"]*)"|'([^']*)'|([^\]\s]*)))?\s*\]''');

  static SimpleSelector parse(String selector) {
    String? tag;
    String? id;
    final classes = <String>[];
    final attrs = <String, String?>{};
    for (final m in _part.allMatches(selector.trim())) {
      final simple = m.group(1);
      if (simple != null) {
        if (simple.startsWith('#')) {
          id = simple.substring(1);
        } else if (simple.startsWith('.')) {
          classes.add(simple.substring(1));
        } else {
          tag = simple.toLowerCase();
        }
      } else {
        attrs[m.group(2)!] = m.group(3) ?? m.group(4) ?? m.group(5);
      }
    }
    return SimpleSelector(tag, id, classes, attrs);
  }

  bool matches(SElement e) {
    if (tag != null && tag != '*' && e.tagName.toLowerCase() != tag) return false;
    if (id != null && e.attributes['id'] != id) return false;
    if (classes.isNotEmpty) {
      final cl = e.classList;
      for (final c in classes) {
        if (!cl.contains(c)) return false;
      }
    }
    for (final a in attrs.entries) {
      final v = e.getAttribute(a.key);
      if (v == null) return false;
      if (a.value != null && v != a.value) return false;
    }
    return true;
  }
}

/// ASCII lowercase (the DOM's attribute name normalization), returning
/// [name] itself when it has no uppercase ASCII letter.
String asciiLowerCase(String name) {
  for (var i = 0; i < name.length; i++) {
    final c = name.codeUnitAt(i);
    if (c >= 0x41 && c <= 0x5A) {
      final out = StringBuffer(name.substring(0, i));
      for (var j = i; j < name.length; j++) {
        final d = name.codeUnitAt(j);
        out.writeCharCode(d >= 0x41 && d <= 0x5A ? d + 0x20 : d);
      }
      return out.toString();
    }
  }
  return name;
}
