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

/// ngast `_allWhitespace`.
final RegExp _whitespaceRun = RegExp(r'\s\s+', multiLine: true);
const String _nbsp = ' ';
const String _preservedNbsp = '';

/// Applies the AngularDart dialect to [nodes] (in place), minimizing
/// whitespace unless [preserveWhitespace] (`@Component(preserveWhitespace:
/// true)`).
List<html.Node> angularDartTemplateNodes(List<html.Node> nodes, {required bool preserveWhitespace}) =>
    _process(nodes, !preserveWhitespace);

List<html.Node> _process(List<html.Node> nodes, bool minimize) {
  // Comments are not rendered by AngularDart: they are ignored as siblings.
  final siblings = [for (final n in nodes) if (n is! html.Comment) n];
  final out = <html.Node>[];
  // ngast `_visitRemovingWhitespace`: the text nodes of this level are
  // minimized first, each against the previous node as kept (null when
  // removed) and the next node as written, then the elements recursively.
  html.Node? previous;
  var s = 0;
  for (final node in nodes) {
    if (node is html.Comment) {
      out.add(node);
      continue;
    }
    final next = s + 1 < siblings.length ? siblings[s + 1] : null;
    s++;
    html.Node? kept = node;
    if (node is html.Text) {
      kept = minimize ? _minimize(node, previous, next) : node;
      if (kept != null) out.add(_replaceNgsp(kept as html.Text));
    } else {
      out.add(node);
    }
    previous = kept;
  }
  for (final node in out) {
    if (node is! html.Element) continue;
    if (node.name == 'template') node.name = 'ng-template';
    var minimizeChildren = minimize && !_preserveElements.contains(node.name);
    final preserve = node.attrs.indexWhere((a) => a.name == _preserveWhitespaceAttribute);
    if (preserve >= 0) {
      node.attrs = [...node.attrs]..removeAt(preserve);
      minimizeChildren = false;
    }
    node.children = _process(node.children, minimizeChildren);
  }
  return out;
}

/// Whether whitespace next to [node] can be removed (ngast
/// `_shouldCollapseAdjacentTo`): the start or end of the parent, a
/// non-inline element, or a template / container whose edge child (the
/// last one when [last]) is. `<ng-content>` (ngast's `EmbeddedContentAst`)
/// may project inline nodes: whitespace next to it is kept.
bool _collapsible(html.Node? node, {bool last = false}) {
  if (node == null) return true;
  if (node is! html.Element) return false;
  final name = node.name;
  if (name == 'ng-content') return false;
  if (name != 'ng-template' && name != 'template' && name != 'ng-container') return !_inlineElements.contains(name);
  // ngast `_shouldCollapseWrapperNode`.
  final children = [for (final c in node.children) if (c is! html.Comment) c];
  if (children.isEmpty) return false;
  var edge = last ? children.last : children.first;
  if (edge is html.Text && edge.value.trim().isEmpty) {
    if (children.length == 1) return false;
    edge = last ? children[children.length - 2] : children[1];
  }
  return _collapsible(edge);
}

html.Text? _minimize(html.Text text, html.Node? previous, html.Node? next) {
  final trimLeft = _collapsible(previous, last: true);
  final trimRight = _collapsible(next);
  if (trimLeft && trimRight && text.value.trim().isEmpty && !text.value.contains(_nbsp)) return null;
  // ngast `_collapseWhitespace`, on the text tokens (interpolations kept).
  final tokens = [
    for (final t in text.tokens)
      t.type == TokenType.TEXT
          ? Token(t.type, [t.parts[0].replaceAll(_nbsp, _preservedNbsp).replaceAll(_whitespaceRun, ' ')], t.sourceSpan)
          : t,
  ];
  if (trimLeft && tokens.isNotEmpty && tokens.first.type == TokenType.TEXT) {
    tokens.first.parts = [tokens.first.parts[0].trimLeft()];
  }
  if (trimRight && tokens.isNotEmpty && tokens.last.type == TokenType.TEXT) {
    tokens.last.parts = [tokens.last.parts[0].trimRight()];
  }
  for (final t in tokens) {
    if (t.type == TokenType.TEXT) t.parts = [t.parts[0].replaceAll(_preservedNbsp, _nbsp)];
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
