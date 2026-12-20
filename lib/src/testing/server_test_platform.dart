// The server test platform (Angular's `platformServerTesting()` /
// `ServerTestingModule`): renders into the server DOM in the VM.
import '../common/location/injectables.dart' show ensureLocationInjectables;
import '../core/render/key_events.dart';
import '../core/render/renderer.dart';
import '../core/zone/ng_zone.dart' show bindEventListenerToZone;
import '../platform/server/dom.dart';
import '../platform/server/render.dart' show serverPlatformInjectorProviders, serverPlatformProviders;
import '../platform/server/server_renderer.dart';
import 'css_selector.dart';
import 'observed_renderer.dart';
import 'test_platform.dart';

/// Test platform rendering into a server DOM document (one per test
/// module).
class ServerTestPlatform extends TestPlatform {
  const ServerTestPlatform({this.platformId = 'server', this.url = '/'});

  /// `'server'` by default. Tests of browser behavior over the server DOM
  /// (triggers, after-render hooks) can use `'browser'`.
  @override
  final String platformId;

  /// The URL of the test application (INITIAL_URL).
  final String url;

  @override
  TestComponentRenderer createRenderer() {
    final doc = SDocument();
    doc.body; // Creates <html><head></head><body></body></html>.
    return TestServerRenderer(doc);
  }

  @override
  List<Object> providers(TestComponentRenderer renderer) {
    ensureLocationInjectables();
    return serverPlatformProviders((renderer as TestServerRenderer).document, renderer);
  }

  @override
  List<Object> platformProviders(TestComponentRenderer renderer) =>
      serverPlatformInjectorProviders((renderer as TestServerRenderer).document, url: url);
}

/// The server test platform (Angular's `platformServerTesting()`).
TestPlatform platformServerTesting({String url = '/'}) => ServerTestPlatform(url: url);

typedef _Listener = void Function(DomEvent event);

/// [ServerRenderer] that keeps listeners (so tests can dispatch events),
/// records bound properties and implements [TestComponentRenderer].
class TestServerRenderer extends ServerRenderer implements TestComponentRenderer, ComponentRendererObserver {
  TestServerRenderer(super.document);

  late final ObservedRenderers _componentRenderers = ObservedRenderers(this);

  final Expando<Map<String, List<_Listener>>> _listeners = Expando<Map<String, List<_Listener>>>('ngxTestListeners');
  final Map<String, Map<String, List<_Listener>>> _globalListeners = {};
  final Expando<Map<String, Object?>> _properties = Expando<Map<String, Object?>>('ngxTestProperties');

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) =>
      _componentRenderers.wrap(super.createRenderer(hostElement, type), this);

  @override
  void setProperty(Object el, String name, Object? value) {
    recordProperty(el, name, value);
    super.setProperty(el, name, value);
  }

  @override
  void recordProperty(Object el, String name, Object? value) => (_properties[el] ??= <String, Object?>{})[name] = value;

  // The server renderer ignores listeners: all of them are kept here.
  @override
  void Function() listenWith(Renderer renderer, Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      listen(target, eventName, callback, options);

  @override
  ElementHandle elementHandleWith(Renderer renderer, Object element) => elementHandle(element);

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) {
    callback = traceListener(target, eventName, callback);
    final removeFromPlugin = listenWithPlugin(target, eventName, callback, options);
    if (removeFromPlugin != null) return removeFromPlugin;
    // As in the browser renderer (and zone.js' addEventListener): the
    // listener runs in the zone that registered it, as an event task of the
    // NgZone.
    callback = bindEventListenerToZone(callback);
    final key = parseKeyEventName(eventName);
    final String domEvent;
    _Listener listener;
    if (key != null) {
      domEvent = key.domEventName;
      listener = (e) {
        if (matchEventFullKeyCode(e, key.fullKey)) callback(e);
      };
    } else {
      domEvent = eventName;
      listener = callback;
    }
    final Map<String, List<_Listener>> byType;
    if (target is String) {
      byType = _globalListeners[target] ??= {};
    } else {
      byType = _listeners[target] ??= {};
    }
    void remove() => byType[domEvent]?.remove(listener);
    if (options?.once ?? false) {
      final inner = listener;
      listener = (e) {
        remove();
        inner(e);
      };
    }
    (byType[domEvent] ??= []).add(listener);
    return remove;
  }

  @override
  ElementHandle elementHandle(Object element) => _TestElementHandle(element as SElement, this);

  // ---------------------------------------------------------------------------
  // TestComponentRenderer
  // ---------------------------------------------------------------------------

  @override
  Object insertRootElement(String rootElementId, [String? tagName]) {
    removeAllRootElements();
    final root = SElement(tagName ?? 'div')..setAttribute('id', rootElementId);
    document.body.appendChild(root);
    return root;
  }

  @override
  void removeAllRootElements() {
    for (final e in serverQuerySelectorAll(document, '[id^=root]')) {
      e.remove();
    }
  }

  @override
  Object? parentOf(Object node) => (node as SNode).parent;

  @override
  List<Object> childNodesOf(Object node) => node is SParentNode ? List<Object>.of(node.children) : const [];

  @override
  int nodeTypeOf(Object node) => (node as SNode).nodeType;

  @override
  String nodeNameOf(Object node) => node is SElement ? node.tagName.toLowerCase() : (node as SNode).nodeName;

  @override
  Map<String, String> attributesOf(Object element) => Map<String, String>.of((element as SElement).attributes);

  @override
  String textContentOf(Object node) => (node as SNode).textContent;

  @override
  String outerHtmlOf(Object node) => (node as SNode).outerHtml;

  @override
  bool matchesSelector(Object element, String selector) => ServerCssSelector.parse(selector).matches(element as SElement);

  @override
  List<Object> querySelectorAll(Object root, String selector) => serverQuerySelectorAll(root as SParentNode, selector);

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
          bool bubbles = true}) =>
      TestDomEvent(type,
          target: _eventTarget(target),
          key: key,
          code: code,
          altKey: altKey,
          ctrlKey: ctrlKey,
          metaKey: metaKey,
          shiftKey: shiftKey,
          bubbles: bubbles);

  DomEventTarget? _eventTarget(Object target) => target is SElement ? _TestElementHandle(target, this) : null;

  /// Dispatches [event] to [target] and, if it bubbles, to its ancestors,
  /// the `document` and the `window` listeners (the `'body'` listeners run
  /// when it reaches the body element).
  @override
  bool dispatchEvent(Object target, DomEvent event) {
    final e = event is TestDomEvent ? event : null;
    final bubbles = e?.bubbles ?? true;
    SNode? node = target as SNode;
    while (node != null) {
      e?._currentTarget = _eventTarget(node);
      _invoke(_listeners[node], event);
      if (identical(node, document.body)) _invoke(_globalListeners['body'], event);
      if (node is SDocument) _invoke(_globalListeners['document'], event);
      if (!bubbles || (e?._propagationStopped ?? false)) return !event.defaultPrevented;
      node = node.parent;
    }
    _invoke(_globalListeners['window'], event);
    return !event.defaultPrevented;
  }

  void _invoke(Map<String, List<_Listener>>? byType, DomEvent event) {
    final listeners = byType?[event.type];
    if (listeners == null || listeners.isEmpty) return;
    for (final l in List<_Listener>.of(listeners)) {
      l(event);
    }
  }
}

/// A [DomEvent] dispatched by the server test platform.
class TestDomEvent implements DomEvent, KeyCodeEvent {
  TestDomEvent(this.type,
      {this.target,
      this.key,
      this.code,
      this.keyCode = 0,
      this.altKey = false,
      this.ctrlKey = false,
      this.metaKey = false,
      this.shiftKey = false,
      this.clientX,
      this.clientY,
      this.button,
      this.bubbles = true});

  @override
  final String type;
  @override
  final DomEventTarget? target;
  @override
  final String? key;
  @override
  final String? code;
  @override
  final int keyCode;
  @override
  final bool altKey;
  @override
  final bool ctrlKey;
  @override
  final bool metaKey;
  @override
  final bool shiftKey;
  @override
  final num? clientX;
  @override
  final num? clientY;
  @override
  final int? button;

  /// Whether the event propagates to the ancestors of its target.
  final bool bubbles;

  DomEventTarget? _currentTarget;
  bool _propagationStopped = false;
  bool _defaultPrevented = false;

  @override
  DomEventTarget? get currentTarget => _currentTarget;

  @override
  void preventDefault() => _defaultPrevented = true;

  @override
  void stopPropagation() => _propagationStopped = true;

  @override
  bool get defaultPrevented => _defaultPrevented;

  @override
  Object get native => this;

  @override
  String toString() => 'TestDomEvent($type)';
}

/// Element handle whose interaction methods dispatch events, like a DOM.
class _TestElementHandle extends ServerElementHandle {
  _TestElementHandle(SElement element, this._testRenderer) : super(element, _testRenderer);
  final TestServerRenderer _testRenderer;

  @override
  void click() => _testRenderer.dispatchEvent(element, _testRenderer.createEvent('click', element));

  @override
  void focus({bool preventScroll = false, bool? focusVisible}) =>
      _testRenderer.dispatchEvent(element, _testRenderer.createEvent('focus', element, bubbles: false));

  @override
  void blur() => _testRenderer.dispatchEvent(element, _testRenderer.createEvent('blur', element, bubbles: false));
}
