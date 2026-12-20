// The browser test platform (Angular's `platformBrowserTesting()` /
// `BrowserTestingModule` and `DOMTestComponentRenderer`).

import 'package:web/web.dart' as web;

import '../common/location/injectables.dart' show ensureLocationInjectables;
import '../core/render/renderer.dart';
import '../platform/browser/bootstrap.dart' 
    show browserPlatformInjectorProviders, browserPlatformProviders, requestAnimationFrameScheduler;
import '../platform/browser/dom_renderer.dart';
import 'observed_renderer.dart';
import 'test_platform.dart';

/// Test platform rendering into the page's document.
class BrowserTestPlatform extends TestPlatform {
  const BrowserTestPlatform({this.useAnimationFrames = false});

  /// Whether scheduled change detection waits for animation frames (as
  /// applications do). Off by default: ticks run in microtasks, so
  /// `whenStable()` and `fakeAsync` do not depend on frame timing.
  final bool useAnimationFrames;

  @override
  String get platformId => 'browser';

  @override
  TestComponentRenderer createRenderer() => TestDomRenderer();

  @override
  List<Object> providers(TestComponentRenderer renderer) {
    ensureLocationInjectables();
    return browserPlatformProviders(renderer);
  }

  @override
  List<Object> platformProviders(TestComponentRenderer renderer) => browserPlatformInjectorProviders();

  @override
  void Function(void Function() callback)? get frameScheduler =>
      useAnimationFrames ? requestAnimationFrameScheduler : null;
}

/// The browser test platform (Angular's `platformBrowserTesting()`).
TestPlatform platformBrowserTesting() => const BrowserTestPlatform();

/// [DomRenderer] that records bound properties and implements
/// [TestComponentRenderer].
class TestDomRenderer extends DomRenderer implements TestComponentRenderer, ComponentRendererObserver {
  TestDomRenderer([super.document]);

  late final ObservedRenderers _componentRenderers = ObservedRenderers(this);

  final Expando<Map<String, Object?>> _properties = Expando<Map<String, Object?>>('ngxTestProperties');

  @override
  void setProperty(Object el, String name, Object? value) {
    recordProperty(el, name, value);
    super.setProperty(el, name, value);
  }

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) =>
      _componentRenderers.wrap(super.createRenderer(hostElement, type), this);

  @override
  void recordProperty(Object el, String name, Object? value) => (_properties[el] ??= <String, Object?>{})[name] = value;

  @override
  void Function() listenWith(Renderer renderer, Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      renderer.listen(target, eventName, callback, options);

  @override
  ElementHandle elementHandleWith(Renderer renderer, Object element) => renderer.elementHandle(element);

  @override
  Object insertRootElement(String rootElementId, [String? tagName]) {
    removeAllRootElements();
    final root = document.createElement(tagName ?? 'div')..setAttribute('id', rootElementId);
    document.body!.appendChild(root);
    return root;
  }

  @override
  void removeAllRootElements() {
    final roots = document.querySelectorAll('[id^=root]');
    for (var i = 0; i < roots.length; i++) {
      final n = roots.item(i)!;
      n.parentNode?.removeChild(n);
    }
  }

  @override
  Object? parentOf(Object node) => (node as web.Node).parentNode;

  @override
  List<Object> childNodesOf(Object node) {
    final list = (node as web.Node).childNodes;
    return [for (var i = 0; i < list.length; i++) list.item(i)!];
  }

  @override
  int nodeTypeOf(Object node) => (node as web.Node).nodeType;

  @override
  String nodeNameOf(Object node) => (node as web.Node).nodeName.toLowerCase();

  @override
  Map<String, String> attributesOf(Object element) {
    final attrs = (element as web.Element).attributes;
    return {
      for (var i = 0; i < attrs.length; i++) attrs.item(i)!.name: attrs.item(i)!.value,
    };
  }

  @override
  String textContentOf(Object node) => (node as web.Node).textContent ?? '';

  @override
  String outerHtmlOf(Object node) {
    final n = node as web.Node;
    if (n.nodeType == web.Node.ELEMENT_NODE) return (n as web.Element).outerHTML.toString();
    return n.textContent ?? '';
  }

  @override
  bool matchesSelector(Object element, String selector) => (element as web.Element).matches(selector);

  @override
  List<Object> querySelectorAll(Object root, String selector) {
    // `is` checks on package:web types only check for a JS object.
    final node = root as web.Node;
    final list = node.nodeType == web.Node.DOCUMENT_NODE
        ? (node as web.Document).querySelectorAll(selector)
        : (node as web.Element).querySelectorAll(selector);
    return [for (var i = 0; i < list.length; i++) list.item(i)!];
  }

  @override
  Map<String, Object?> boundPropertiesOf(Object element) =>
      Map<String, Object?>.of(_properties[element] ?? const <String, Object?>{});

  @override
  DomEvent createEvent(String type, Object target,
      {String? key,
      String? code,
      bool altKey = false,
      bool ctrlKey = false,
      bool metaKey = false,
      bool shiftKey = false,
      bool bubbles = true}) {
    final web.Event event;
    if (key != null || code != null || type.startsWith('key')) {
      event = web.KeyboardEvent(
          type,
          web.KeyboardEventInit(
              bubbles: bubbles,
              cancelable: true,
              key: key ?? '',
              code: code ?? '',
              altKey: altKey,
              ctrlKey: ctrlKey,
              metaKey: metaKey,
              shiftKey: shiftKey));
    } else if (const {'click', 'dblclick', 'mousedown', 'mouseup', 'mouseover', 'mouseout', 'mouseenter', 'mouseleave', 'mousemove'}
        .contains(type)) {
      event = web.MouseEvent(
          type,
          web.MouseEventInit(
              bubbles: bubbles,
              cancelable: true,
              altKey: altKey,
              ctrlKey: ctrlKey,
              metaKey: metaKey,
              shiftKey: shiftKey));
    } else {
      event = web.Event(type, web.EventInit(bubbles: bubbles, cancelable: true));
    }
    return BrowserDomEvent(event);
  }

  @override
  bool dispatchEvent(Object target, DomEvent event) =>
      (target as web.EventTarget).dispatchEvent(event.native as web.Event);
}

