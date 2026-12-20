// Port of angular/packages/platform-browser/src/dom/shared_styles_host.ts
// (SharedStylesHost) and core/src/render3/interfaces/shared_styles_host.ts.
//
// Platform-neutral: the DOM is reached through [StyleDom], implemented by the
// browser renderer (package:web) and by the server renderer (SSR DOM), so the
// same code inserts, reuses and removes styles on both platforms.
import '../di/injector.dart' show OnDestroy;
import '../view/view.dart' show ngDevModeEnabled;

/// The style elements attribute holding the `APP_ID` of the application that
/// rendered them on the server.
const String appIdAttributeName = 'ng-app-id';

/// DOM operations needed by the component styles machinery
/// ([SharedStylesHost], shadow DOM renderers) that are not part of
/// `Renderer`. Implemented by the platform renderers.
abstract interface class StyleDom {
  /// The `<head>` of the document.
  Object get head;

  /// Creates an HTML element.
  Object createElement(String tagName);

  /// The lower-case local name of [element].
  String localName(Object element);

  String? getAttribute(Object element, String name);
  void setAttribute(Object element, String name, String value);
  void removeAttribute(Object element, String name);

  /// The text content of [node].
  String textContent(Object node);
  void setTextContent(Object node, String text);

  void appendChild(Object parent, Object child);

  /// Removes [node] from its parent, if any.
  void remove(Object node);
  Object? parentNode(Object node);

  /// The elements under [root] matching [selector], a compound selector
  /// such as `style[ng-app-id="ng"]`.
  List<Object> querySelectorAll(Object root, String selector);

  /// The node receiving the styles of a component hosted by [hostElement]
  /// (port of `getStyleHost` in `component_ref.ts`): the shadow root
  /// [hostElement] is in, or else the document head.
  Object styleHostOf(Object hostElement);

  /// Attaches an open shadow root to [element]
  /// (`element.attachShadow({mode: 'open'})`) and returns it.
  Object attachShadow(Object element);

  /// The open shadow root of [element], if any.
  Object? shadowRootOf(Object element);

  /// The path of the document's `<base href>` (Angular's
  /// `DomAdapter.getBaseHref`), or null.
  String? get baseHref;
}

/// A record of usage for a specific style including all elements added to
/// the DOM that contain a given style.
class _UsageRecord {
  _UsageRecord(this.usage, this.elements);
  int usage;
  List<Object> elements;

  /// Whether [SharedStylesHost.debugClear] removed the elements: the next
  /// usage adds them again.
  bool cleared = false;
}

Object _createStyleElement(StyleDom dom, String style) {
  final element = dom.createElement('style');
  dom.setTextContent(element, style);
  return element;
}

/// Creates a `<link rel="stylesheet">` element for the external stylesheet
/// [url] (Angular's `createLinkElement`).
Object createLinkElement(StyleDom dom, String url) {
  final element = dom.createElement('link');
  dom.setAttribute(element, 'rel', 'stylesheet');
  dom.setAttribute(element, 'href', url);
  return element;
}

/// Manages the stylesheets of the components of an application: inserts a
/// `<style>` (inline styles) or `<link rel="stylesheet">` (external runtime
/// styles) element per distinct style into each style host (the document
/// head and the shadow roots of shadow DOM components), counts its usages
/// and removes it when no component uses it anymore.
///
/// On the server, the elements get an `ng-app-id` attribute; on the client,
/// the elements the server rendered for the same `APP_ID` are reused instead
/// of being inserted again.
class SharedStylesHost implements OnDestroy {
  /// Creates the styles host of the application [appId] and collects the
  /// styles rendered on the server for it.
  SharedStylesHost(this._dom, this.appId, {this.nonce, this.serverMode = false}) {
    final added = _addServerStyles();
    if (added) _hosts.add(_dom.head);
    if (ngDevModeEnabled) {
      _debugHosts
        ..removeWhere((host) => host.target == null)
        ..add(WeakReference(this));
    }
  }

  /// The hosts of the page, in development.
  static final List<WeakReference<SharedStylesHost>> _debugHosts = [];

  /// Removes the styles of every component from the page, in development. The
  /// components created afterwards add theirs again.
  static void debugClear() {
    for (final host in _debugHosts) {
      host.target?._debugClear();
    }
  }

  void _debugClear() {
    for (final record in [..._inline.values, ..._external.values]) {
      _removeElements(record.elements);
      record
        ..elements = []
        ..cleared = true;
    }
  }

  final StyleDom _dom;

  /// The `APP_ID` of the application.
  final String appId;

  /// The CSP nonce set on inserted elements (Angular's `CSP_NONCE`).
  final String? nonce;

  /// Whether the application renders on the server (Angular's
  /// `ngServerMode`): elements get the `ng-app-id` attribute.
  final bool serverMode;

  /// Usage of inline style content (`styles` of components) and its
  /// `<style>` elements.
  final Map<String, _UsageRecord> _inline = {};

  /// Usage of external style URLs (`ɵɵExternalStylesFeature`) and their
  /// `<link>` elements.
  final Map<String, _UsageRecord> _external = {};

  /// The nodes styles are attached to, in insertion order. A list compared
  /// with `==`, which is JS identity for browser nodes on every compiler
  /// (wasm boxes JS references, so `identical` cannot be used).
  final List<Object> _hosts = [];

  /// Port of `addServerStyles`: adopts the style elements of the head with
  /// an `ng-app-id` attribute matching [appId]. Returns whether any was
  /// found.
  bool _addServerStyles() {
    final head = _dom.head;
    final elements = [
      ..._dom.querySelectorAll(head, 'style[$appIdAttributeName="$appId"]'),
      ..._dom.querySelectorAll(head, 'link[$appIdAttributeName="$appId"]'),
    ];
    if (elements.isEmpty) return false;
    for (final element in elements) {
      _dom.removeAttribute(element, appIdAttributeName);
      if (_dom.localName(element) == 'link') {
        // Only the file name of the href is used: it is generated at build
        // time with a unique value to prevent duplicates.
        final href = _dom.getAttribute(element, 'href') ?? '';
        _external[href.substring(href.lastIndexOf('/') + 1)] = _UsageRecord(0, [element]);
      } else {
        final text = _dom.textContent(element);
        if (text.isNotEmpty) _inline[text] = _UsageRecord(0, [element]);
      }
    }
    return true;
  }

  /// Adds a usage of the inline [styles] and the external stylesheet [urls].
  void addStyles(List<String> styles, [List<String>? urls]) {
    for (final value in styles) {
      _addUsage(value, _inline, _createStyleElement);
    }
    if (urls != null) {
      for (final value in urls) {
        _addUsage(value, _external, createLinkElement);
      }
    }
  }

  /// Removes a usage of the inline [styles] and the external stylesheet
  /// [urls], removing their elements from the DOM when no longer used.
  void removeStyles(List<String> styles, [List<String>? urls]) {
    for (final value in styles) {
      _removeUsage(value, _inline);
    }
    if (urls != null) {
      for (final value in urls) {
        _removeUsage(value, _external);
      }
    }
  }

  void _addUsage(String value, Map<String, _UsageRecord> usages, Object Function(StyleDom dom, String value) creator) {
    final record = usages[value];
    if (record != null) {
      if (ngDevModeEnabled && record.usage == 0) {
        // A usage count of zero indicates a preexisting server generated
        // style. This attribute is solely used for debugging SSR style reuse.
        for (final element in record.elements) {
          _dom.setAttribute(element, 'ng-style-reused', '');
        }
      }
      if (ngDevModeEnabled && record.cleared) {
        record
          ..elements = [for (final host in _hosts) _addElement(host, creator(_dom, value))]
          ..cleared = false;
      }
      record.usage++;
    } else {
      usages[value] = _UsageRecord(1, [for (final host in _hosts) _addElement(host, creator(_dom, value))]);
    }
  }

  void _removeUsage(String value, Map<String, _UsageRecord> usages) {
    final record = usages[value];
    if (record == null) return;
    record.usage--;
    if (record.usage <= 0) {
      _removeElements(record.elements);
      usages.remove(value);
    }
  }

  void _removeElements(List<Object> elements) {
    for (final element in elements) {
      _dom.remove(element);
    }
  }

  /// Removes every style element added by this host.
  @override
  void ngOnDestroy() {
    for (final record in [..._inline.values, ..._external.values]) {
      _removeElements(record.elements);
    }
    _hosts.clear();
  }

  /// Adds a node receiving the styles, and adds the styles in use to it.
  void addHost(Object hostNode) {
    if (_hosts.contains(hostNode)) return;
    _hosts.add(hostNode);
    _inline.forEach((style, record) {
      if (record.cleared) return;
      record.elements.add(_addElement(hostNode, _createStyleElement(_dom, style)));
    });
    _external.forEach((url, record) {
      if (record.cleared) return;
      record.elements.add(_addElement(hostNode, createLinkElement(_dom, url)));
    });
  }

  /// Removes a node from the style hosts, and the style elements added to it.
  void removeHost(Object hostNode) {
    _hosts.remove(hostNode);
    for (final record in [..._inline.values, ..._external.values]) {
      final remaining = <Object>[];
      for (final element in record.elements) {
        if (_dom.parentNode(element) == hostNode) {
          _dom.remove(element);
        } else {
          remaining.add(element);
        }
      }
      record.elements = remaining;
    }
  }

  Object _addElement(Object host, Object element) {
    final nonce = this.nonce;
    if (nonce != null && nonce.isNotEmpty) _dom.setAttribute(element, 'nonce', nonce);
    // The application id lets the client reuse the element.
    if (serverMode) _dom.setAttribute(element, appIdAttributeName, appId);
    _dom.appendChild(host, element);
    return element;
  }
}
