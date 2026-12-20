// Port of the directive-matching helpers of
// angular/packages/language-service/src/utils/index.ts.
library;

import '../compiler/directive_matching.dart';
import '../compiler/render3/r3_ast.dart' as t;

/// Attributes of an element or template that participate in selector
/// matching (Angular's `getAttributes`).
List<t.Node> selectorAttributesOf(t.Node node) {
  if (node is t.Element) return [...node.attributes, ...node.inputs, ...node.outputs];
  if (node is t.Template) return [...node.attributes, ...node.inputs, ...node.outputs, ...node.templateAttrs];
  return const [];
}

String _toAttributeCssSelector(t.Node attribute) {
  String selector;
  if (attribute is t.BoundEvent) {
    selector = '[${attribute.name}]';
  } else if (attribute is t.BoundAttribute) {
    selector = '[${attribute.name}]';
  } else {
    final a = attribute as t.TextAttribute;
    selector = '[${a.name}=${a.valueSpan?.toString() ?? ''}]';
  }
  // Dollar signs are literal characters, not selector syntax.
  return selector.replaceAll(r'$', r'\$');
}

String _nameOf(t.Node attribute) => switch (attribute) {
      t.BoundEvent(:final name) => name,
      t.BoundAttribute(:final name) => name,
      t.TextAttribute(:final name) => name,
      _ => '',
    };

/// The node name used for selector matching (`ng-template` for templates
/// without a tag).
String nodeNameOf(t.Node node) =>
    node is t.Template ? (node.tagName ?? 'ng-template') : (node is t.Element ? node.name : '');

/// A CSS selector describing [element] (Angular's `makeElementSelector`).
String makeElementSelector(t.Node element) =>
    nodeNameOf(element) + selectorAttributesOf(element).map(_toAttributeCssSelector).join();

/// Directives of [directives] matching [selector].
Set<T> directiveMatchesForSelector<T>(List<T> directives, String selector, String? Function(T) selectorOf) {
  try {
    final selectors = CssSelector.parse(selector);
    if (selectors.isEmpty) return {};
    final out = <T>{};
    for (final dir in directives) {
      final s = selectorOf(dir);
      if (s == null) continue;
      final matcher = SelectorMatcher<Object?>();
      matcher.addSelectables(CssSelector.parse(s, angularDart: true));
      if (selectors.any((sel) => matcher.match(sel, null))) out.add(dir);
    }
    return out;
  } on Object {
    // An invalid selector matches nothing.
    return {};
  }
}

/// Directives matching [element] because its tag name is present (Angular's
/// `getDirectiveMatchesForElementTag`).
Set<T> directiveMatchesForElementTag<T>(t.Node element, List<T> directives, String? Function(T) selectorOf) {
  final allAttrs = selectorAttributesOf(element).map(_toAttributeCssSelector).join();
  final all = directiveMatchesForSelector(directives, nodeNameOf(element) + allAttrs, selectorOf);
  final withoutElement = directiveMatchesForSelector(directives, allAttrs, selectorOf);
  return all.difference(withoutElement);
}

/// Directives matching [host] because of attribute [name] (Angular's
/// `getDirectiveMatchesForAttribute`).
Set<T> directiveMatchesForAttribute<T>(String name, t.Node host, List<T> directives, String? Function(T) selectorOf) {
  final attributes = selectorAttributesOf(host);
  final all = directiveMatchesForSelector(
      directives, nodeNameOf(host) + attributes.map(_toAttributeCssSelector).join(), selectorOf);
  final without = directiveMatchesForSelector(directives,
      nodeNameOf(host) + attributes.where((a) => _nameOf(a) != name).map(_toAttributeCssSelector).join(), selectorOf);
  return all.difference(without);
}

/// The markdown text of a raw Dart doc comment (`///` lines or `/** */`).
String? docCommentText(String? raw) {
  if (raw == null) return null;
  final lines = <String>[];
  if (raw.startsWith('/**')) {
    var body = raw.substring(3);
    if (body.endsWith('*/')) body = body.substring(0, body.length - 2);
    for (var line in body.split('\n')) {
      line = line.trimLeft();
      if (line.startsWith('*')) line = line.substring(1);
      if (line.startsWith(' ')) line = line.substring(1);
      lines.add(line.trimRight());
    }
  } else {
    for (var line in raw.split('\n')) {
      line = line.trim();
      if (line.startsWith('///')) line = line.substring(3);
      if (line.startsWith(' ')) line = line.substring(1);
      lines.add(line);
    }
  }
  while (lines.isNotEmpty && lines.first.isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines.isEmpty ? null : lines.join('\n');
}
