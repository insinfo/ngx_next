// AngularDart template dialect: the HTML-level differences of AngularDart
// templates, applied to the HTML AST before it is turned into the render3
// AST (see `ParseTemplateOptions.angularDart`).
//
// - `<template>` is AngularDart's `<ng-template>` (ngast `parser/recursive.dart`,
//   `template` elements become `EmbeddedTemplateAst`s).
// - Whitespace minimization follows ngast `visitors/whitespace.dart`
//   (`MinimizeWhitespaceVisitor`) instead of Angular's `WhitespaceVisitor`:
//   whitespace next to inline elements (`<span>a</span> <b>b</b>`) is kept
//   as a single space, `<pre>` and elements with the `@preserveWhitespace`
//   attribute keep theirs, and `&ngsp;` is a space that is never removed.
//
// Ported in part from ngast (AngularDart). Copyright (c) 2014-2020 Dart
// Project Authors. BSD license, see lib/src/compat/LICENSE.
library;

import '../ml_parser/ast.dart' as html;
import '../ml_parser/entities.dart' show NGSP_UNICODE;
import '../ml_parser/tokens.dart';

/// Elements around which whitespace is significant (ngast
/// `visitors/whitespace.dart` `_inlineElements`).
const Set<String> _inlineElements = {
  'a', 'abbr', 'acronym', 'b', 'bdo', 'big', 'br', 'button', 'cite', 'code', 'dfn', 'em', 'i', 'img', //
  'input', 'kbd', 'label', 'map', 'object', 'q', 'samp', 'script', 'select', 'small', 'span', 'strong', //
  'sub', 'sup', 'textarea', 'time', 'tt', 'var',
};

/// Elements whose content is never minimized.
const Set<String> _preserveElements = {'pre', 'textarea', 'script', 'style'};

/// The attribute keeping the whitespace of an element's content.
const String _preserveWhitespaceAttribute = '@preserveWhitespace';

final RegExp _whitespaceRun = RegExp('[ \t\n\r\f]{2,}');
final RegExp _blank = RegExp(r'^[ \t\n\r\f]*$');
final RegExp _leading = RegExp('^[ \t\n\r\f]+');
final RegExp _trailing = RegExp(r'[ \t\n\r\f]+$');

/// Applies the AngularDart dialect to [nodes] (in place), minimizing
/// whitespace unless [preserveWhitespace] (`@Component(preserveWhitespace:
/// true)`).
List<html.Node> angularDartTemplateNodes(List<html.Node> nodes, {required bool preserveWhitespace}) =>
    _process(nodes, !preserveWhitespace);

List<html.Node> _process(List<html.Node> nodes, bool minimize) {
  final out = <html.Node>[];
  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    if (node is html.Element) {
      if (node.name == 'template') node.name = 'ng-template';
      var minimizeChildren = minimize && !_preserveElements.contains(node.name);
      final preserve = node.attrs.indexWhere((a) => a.name == _preserveWhitespaceAttribute);
      if (preserve >= 0) {
        node.attrs = [...node.attrs]..removeAt(preserve);
        minimizeChildren = false;
      }
      node.children = _process(node.children, minimizeChildren);
      out.add(node);
    } else if (node is html.Text) {
      final text = minimize ? _minimize(node, _sibling(nodes, i, -1), _sibling(nodes, i, 1)) : node;
      if (text != null) out.add(_replaceNgsp(text));
    } else {
      out.add(node);
    }
  }
  return out;
}

/// The sibling of `nodes[i]` in direction [step], comments skipped (they
/// are not rendered).
html.Node? _sibling(List<html.Node> nodes, int i, int step) {
  for (var j = i + step; j >= 0 && j < nodes.length; j += step) {
    if (nodes[j] is! html.Comment) return nodes[j];
  }
  return null;
}

/// Whether whitespace next to [node] can be removed (ngast
/// `_shouldCollapseAdjacentTo`): the start or end of the parent, a
/// non-inline element, or a template / container whose adjacent edge is.
bool _collapsible(html.Node? node, {required bool before}) {
  if (node == null) return true;
  if (node is html.Element) {
    final name = node.name;
    if (name == 'ng-template' || name == 'template' || name == 'ng-container') {
      final children = node.children;
      if (children.isEmpty) return true;
      return _collapsible(_sibling(children, before ? children.length : -1, before ? -1 : 1), before: before);
    }
    return !_inlineElements.contains(name);
  }
  // Text and interpolations, ICU expressions.
  return false;
}

html.Text? _minimize(html.Text text, html.Node? previous, html.Node? next) {
  final collapseBefore = _collapsible(previous, before: true);
  final collapseAfter = _collapsible(next, before: false);
  if (_blank.hasMatch(text.value)) {
    // ngast: removed between collapsible nodes, otherwise a single space.
    if (collapseBefore && collapseAfter) return null;
    final space = Token(TokenType.TEXT, [' '], text.sourceSpan);
    return html.Text(' ', text.sourceSpan, [space], text.i18n);
  }
  final tokens = [
    for (final t in text.tokens)
      t.type == TokenType.TEXT ? Token(t.type, [t.parts[0].replaceAll(_whitespaceRun, ' ')], t.sourceSpan) : t,
  ];
  if (tokens.isNotEmpty && collapseBefore && tokens.first.type == TokenType.TEXT) {
    tokens.first.parts = [tokens.first.parts[0].replaceFirst(_leading, '')];
  }
  if (tokens.isNotEmpty && collapseAfter && tokens.last.type == TokenType.TEXT) {
    tokens.last.parts = [tokens.last.parts[0].replaceFirst(_trailing, '')];
  }
  tokens.removeWhere((t) => t.type == TokenType.TEXT && t.parts[0].isEmpty);
  final value = _valueOf(tokens);
  if (value.isEmpty) return null;
  return html.Text(value, text.sourceSpan, tokens, text.i18n);
}

/// The text of [tokens] (as the HTML parser builds `Text.value`).
String _valueOf(List<Token> tokens) {
  final b = StringBuffer();
  for (final t in tokens) {
    b.write(t.type == TokenType.ENCODED_ENTITY ? t.parts[0] : t.parts.join());
  }
  return b.toString();
}

/// `&ngsp;` (lexed as [NGSP_UNICODE]) is a space minimization keeps.
html.Text _replaceNgsp(html.Text text) {
  if (!text.value.contains(NGSP_UNICODE)) return text;
  final tokens = [
    for (final t in text.tokens)
      t.type == TokenType.TEXT ? Token(t.type, [t.parts[0].replaceAll(NGSP_UNICODE, ' ')], t.sourceSpan) : t,
  ];
  return html.Text(_valueOf(tokens), text.sourceSpan, tokens, text.i18n);
}
