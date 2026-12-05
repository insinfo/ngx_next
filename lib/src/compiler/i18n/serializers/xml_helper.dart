// Ported from angular/packages/compiler/src/i18n/serializers/xml_helper.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port note: serialization writes into a single StringBuffer instead of joining
// intermediate strings; the output is identical.

abstract interface class IVisitor {
  Object? visitTag(Tag tag);
  Object? visitText(Text text);
  Object? visitDeclaration(Declaration decl);
  Object? visitDoctype(Doctype doctype);
}

class _Visitor implements IVisitor {
  _Visitor(this._out);

  final StringBuffer _out;

  @override
  Object? visitTag(Tag tag) {
    _out
      ..write('<')
      ..write(tag.name);
    _serializeAttributes(tag.attrs);

    if (tag.children.isEmpty) {
      _out.write('/>');
      return null;
    }

    _out.write('>');
    for (final node in tag.children) {
      node.visit(this);
    }
    _out
      ..write('</')
      ..write(tag.name)
      ..write('>');
    return null;
  }

  @override
  Object? visitText(Text text) {
    _out.write(text.value);
    return null;
  }

  @override
  Object? visitDeclaration(Declaration decl) {
    _out.write('<?xml');
    _serializeAttributes(decl.attrs);
    _out.write(' ?>');
    return null;
  }

  void _serializeAttributes(Map<String, String> attrs) {
    // TS: `' ' + names.map((n) => `${n}="${v}"`).join(' ')`.
    attrs.forEach((name, value) {
      _out
        ..write(' ')
        ..write(name)
        ..write('="')
        ..write(value)
        ..write('"');
    });
  }

  @override
  Object? visitDoctype(Doctype doctype) {
    _out
      ..write('<!DOCTYPE ')
      ..write(doctype.rootTag)
      ..write(' [\n')
      ..write(doctype.dtd)
      ..write('\n]>');
    return null;
  }
}

String serialize(List<Node> nodes) {
  final out = StringBuffer();
  final visitor = _Visitor(out);
  for (final node in nodes) {
    node.visit(visitor);
  }
  return out.toString();
}

abstract interface class Node {
  Object? visit(IVisitor visitor);
}

class Declaration implements Node {
  Declaration(Map<String, String> unescapedAttrs) {
    unescapedAttrs.forEach((k, v) => attrs[k] = escapeXml(v));
  }

  final Map<String, String> attrs = <String, String>{};

  @override
  Object? visit(IVisitor visitor) => visitor.visitDeclaration(this);
}

class Doctype implements Node {
  Doctype(this.rootTag, this.dtd);

  String rootTag;
  String dtd;

  @override
  Object? visit(IVisitor visitor) => visitor.visitDoctype(this);
}

class Tag implements Node {
  Tag(this.name, [Map<String, String> unescapedAttrs = const <String, String>{}, List<Node>? children])
      : children = children ?? <Node>[] {
    unescapedAttrs.forEach((k, v) => attrs[k] = escapeXml(v));
  }

  String name;
  final Map<String, String> attrs = <String, String>{};
  List<Node> children;

  @override
  Object? visit(IVisitor visitor) => visitor.visitTag(this);
}

class Text implements Node {
  Text(String unescapedValue) : value = escapeXml(unescapedValue);

  String value;

  @override
  Object? visit(IVisitor visitor) => visitor.visitText(this);
}

class CR extends Text {
  CR([int ws = 0]) : super('\n${' ' * ws}');
}

/// Escape `&`, `"`, `'`, `<` and `>` in the given text with encoded entities.
///
/// Single pass equivalent of the upstream chain of global replacements (`&` first).
String escapeXml(String text) {
  final len = text.length;
  var i = 0;
  // Fast path: nothing to escape.
  for (; i < len; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x26 || c == 0x22 || c == 0x27 || c == 0x3c || c == 0x3e) break;
  }
  if (i == len) return text;
  final out = StringBuffer(text.substring(0, i));
  for (; i < len; i++) {
    final c = text.codeUnitAt(i);
    switch (c) {
      case 0x26:
        out.write('&amp;');
      case 0x22:
        out.write('&quot;');
      case 0x27:
        out.write('&apos;');
      case 0x3c:
        out.write('&lt;');
      case 0x3e:
        out.write('&gt;');
      default:
        out.writeCharCode(c);
    }
  }
  return out.toString();
}
