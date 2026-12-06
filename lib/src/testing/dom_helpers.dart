// Platform-neutral DOM helpers for tests (the counterparts of the DOM
// access Angular tests do directly, and of @angular/private/testing's
// `dispatchEvent`), working on the nodes of the current test module's
// renderer: `web.Node`s in the browser, server DOM nodes in the VM.
import 'debug_element.dart' show activeTestRenderer;

/// Dispatches an event of [type] to [target] (bubbling by default) and
/// returns false if a listener called `preventDefault()`. Key events take
/// [key] / [code] and the modifier flags, as `keyup.enter` listeners
/// filter on them.
bool dispatchEvent(Object target, String type,
    {String? key,
    String? code,
    bool altKey = false,
    bool ctrlKey = false,
    bool metaKey = false,
    bool shiftKey = false,
    bool bubbles = true}) {
  final renderer = activeTestRenderer;
  final event = renderer.createEvent(type, target,
      key: key, code: code, altKey: altKey, ctrlKey: ctrlKey, metaKey: metaKey, shiftKey: shiftKey, bubbles: bubbles);
  return renderer.dispatchEvent(target, event);
}

/// The text content of [node].
String textContentOf(Object node) => activeTestRenderer.textContentOf(node);

/// The serialized HTML of [node].
String outerHtmlOf(Object node) => activeTestRenderer.outerHtmlOf(node);

/// The first descendant of [root] matching the CSS [selector], or null.
Object? querySelector(Object root, String selector) {
  final all = activeTestRenderer.querySelectorAll(root, selector);
  return all.isEmpty ? null : all.first;
}

/// The descendants of [root] matching the CSS [selector].
List<Object> querySelectorAll(Object root, String selector) => activeTestRenderer.querySelectorAll(root, selector);

/// The value of attribute [name] of [element], or null.
String? attributeOf(Object element, String name) => activeTestRenderer.attributesOf(element)[name];

/// The lower-case tag name of [element].
String tagNameOf(Object element) => activeTestRenderer.nodeNameOf(element);
