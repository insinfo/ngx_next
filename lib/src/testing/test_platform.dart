// Test platforms: the renderer, document and platform providers TestBed
// creates its test application with (Angular's `platformBrowserTesting()` +
// `BrowserTestingModule` / `platformServerTesting()` + `ServerTestingModule`,
// and the `TestComponentRenderer` that inserts fixture root elements).
//
// The server test platform renders into the server DOM and, unlike the
// server renderer used for SSR, keeps event listeners so tests running in
// the VM can dispatch events (Angular's server platform uses Domino, which
// dispatches events too).
import '../core/render/renderer.dart';

/// Where TestBed renders components: a renderer and the platform providers
/// of a test application.
abstract class TestPlatform {
  const TestPlatform();

  /// `'browser'` or `'server'` (the PLATFORM_ID of test applications).
  String get platformId;

  /// Creates the renderer of a new test module.
  TestComponentRenderer createRenderer();

  /// The providers of a test application using [renderer].
  List<Object> providers(TestComponentRenderer renderer);

  /// The providers of the platform injector of a test application using
  /// [renderer]. Every test module has its own platform.
  List<Object> platformProviders(TestComponentRenderer renderer) => const [];

  /// Frame scheduler of the zoneless scheduler (browser:
  /// requestAnimationFrame), or null to schedule ticks in microtasks.
  void Function(void Function() callback)? get frameScheduler => null;
}

/// The renderer of a test platform: renders components and gives tests
/// platform-neutral access to the nodes it created (Angular's
/// `TestComponentRenderer` plus the DOM access of `DebugElement`).
abstract interface class TestComponentRenderer implements Renderer {
  /// Inserts the host element of a fixture (`<div id="root0">`, or
  /// [tagName]) into the document body, removing the previous ones.
  Object insertRootElement(String rootElementId, [String? tagName]);

  /// Removes the fixture root elements from the document.
  void removeAllRootElements();

  /// The parent node of [node].
  Object? parentOf(Object node);

  /// The child nodes of [node], in document order.
  List<Object> childNodesOf(Object node);

  /// DOM `nodeType`: 1 element, 3 text, 8 comment, 9 document.
  int nodeTypeOf(Object node);

  /// Lower-case tag name of elements, `#text` / `#comment` otherwise.
  String nodeNameOf(Object node);

  /// The attributes of [element], in document order.
  Map<String, String> attributesOf(Object element);

  /// The text content of [node].
  String textContentOf(Object node);

  /// The serialized HTML of [node].
  String outerHtmlOf(Object node);

  /// Whether [element] matches the CSS [selector].
  bool matchesSelector(Object element, String selector);

  /// The descendants of [root] matching [selector], in document order.
  List<Object> querySelectorAll(Object root, String selector);

  /// The DOM properties set by the renderer on [element] (property and host
  /// property bindings), by property name.
  Map<String, Object?> boundPropertiesOf(Object element);

  /// Creates an event of [type] targeting [target].
  DomEvent createEvent(String type, Object target,
      {String? key, String? code, bool altKey, bool ctrlKey, bool metaKey, bool shiftKey, bool bubbles});

  /// Dispatches [event] (see [createEvent]) to its target. Returns false if
  /// a listener called `preventDefault()`.
  bool dispatchEvent(Object target, DomEvent event);
}
