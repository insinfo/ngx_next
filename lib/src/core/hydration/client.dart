// Browser side of non-destructive hydration: views created over
// server-rendered DOM claim its nodes instead of creating new ones.
// Plays the role of Angular's hydration-enabled instruction implementations
// (`locateOrCreateElementNodeImpl`, `locateOrCreateTextNodeImpl`,
// `locateOrCreateElementContainerNode`, `locateOrCreateContainerAnchorImpl`,
// `locateOrCreateContainerRefImpl`), of `retrieveHydrationInfo`
// (utils.ts), `findMatchingDehydratedView` / `removeDehydratedViews`
// (views.ts, cleanup.ts) and `processTextNodeMarkersBeforeHydration`.
import '../debug/debug_registry.dart' as debug;
import '../render/renderer.dart';
import '../view/control_flow.dart' show ComponentHostView, TemplateRef;
import '../view/view.dart';
import 'cursor.dart';
import 'delegating_renderer.dart';
import 'dom.dart';
import 'hooks.dart';
import 'interfaces.dart';
import 'views.dart';

/// The hydration runtime of a browser application whose DOM was rendered
/// by the server with `provideClientHydration()`.
class ClientHydration implements HydrationHooks {
  ClientHydration(this.renderer, this.dom, this.serializedViews);

  /// The application renderer.
  final Renderer renderer;
  final HydrationDom dom;

  /// The serialized component views (TransferState's [nghDataKey]).
  final List<Object?> serializedViews;

  /// Stashes a listener of an element (event replay), set by
  /// `withEventReplay()`.
  void Function(Object element, String eventName, void Function(DomEvent event) listener)? stashListener;

  // Views waiting to be created over server-rendered DOM.
  final Expando<DehydratedView> _pending = Expando('ngh-pending');
  int _pendingCount = 0;

  // Views creating their nodes over server-rendered DOM.
  final Expando<_Session> _sessions = Expando('ngh-session');
  int _activeSessions = 0;

  // Views created over server-rendered DOM, not inserted yet.
  final Expando<bool> _hydrated = Expando('ngh-hydrated');
  int _hydratedCount = 0;

  // Elements claimed by hydration (component hosts are hydrated only if
  // claimed), and the hosts of components.
  // TODO(hydration): these Expandos (and the ones keyed by anchors and
  // elements below) are keyed by DOM nodes, which is correct for the server
  // DOM and dart2js, where a JS node is the same Dart object every time.
  // Under dart2wasm, package:web wrappers of the same node are not
  // `identical`, so hydration needs node keys stored on the JS objects
  // (as `ListenerStash` does with `__jsaction_fns`) to support wasm.
  final Expando<bool> _claimed = Expando('ngh-claimed');
  final Expando<bool> _hosts = Expando('ngh-host');

  // Server-rendered containers located by their view, by anchor (comment
  // anchors) or by element (`ViewContainerRef` on elements).
  final Expando<ContainerSegment> _segments = Expando('ngh-segment');
  final Expando<ContainerSegment> _elementSegments = Expando('ngh-element-segment');

  // The server-rendered views of containers not claimed yet.
  final Expando<List<DehydratedView>> _dehydrated = Expando('ngh-dehydrated');

  /// Containers that had server-rendered views (cleaned up once the
  /// application is stable, see [cleanup]).
  final List<ViewContainer> containersWithDehydratedViews = [];

  /// Statistics (Angular's `ngDevMode.hydratedComponents` & co.).
  int hydratedComponents = 0;
  int hydratedNodes = 0;
  int componentsSkippedHydration = 0;
  int dehydratedViewsRemoved = 0;

  bool _isHost(Object element) => _hosts[element] == true;

  // ----- HydrationHooks ------------------------------------------------------

  @override
  void createView(View view) {
    if (_pendingCount == 0) {
      view.createView();
      return;
    }
    final dehydrated = _pending[view];
    if (dehydrated == null) {
      view.createView();
      return;
    }
    _pending[view] = null;
    _pendingCount--;
    final cursor = HydrationCursor(dom, dehydrated.data,
        parent: dehydrated.parent,
        start: dehydrated.firstChild,
        isHost: _isHost,
        projected: projectedNodesOf(view, dom, dehydratedViews))
      ..onContainer = _onContainer
      ..onElementContainer = _onElementContainer;
    final session = _Session(this, view, dehydrated, cursor);
    _sessions[view] = session;
    _activeSessions++;
    try {
      view.createView();
    } finally {
      _activeSessions--;
      _sessions[view] = null;
    }
    if (view is! ComponentView<Object?>) {
      _hydrated[view] = true;
      _hydratedCount++;
    }
  }

  void _onContainer(Object anchor, ContainerSegment segment) => _segments[anchor] = segment;

  void _onElementContainer(Object element, ContainerSegment segment) => _elementSegments[element] = segment;

  @override
  Renderer nodeRenderer(View view) {
    if (_activeSessions == 0) return view.renderer;
    return _sessions[view]?.renderer ?? view.renderer;
  }

  @override
  bool projectNodes(View view, List<Object> items) => _activeSessions != 0 && _sessions[view] != null;

  @override
  bool isHydratingElement(Object element) => _claimed[element] == true;

  @override
  void prepareRoot(Object hostElement) {
    processTextNodeMarkersBeforeHydration(hostElement);
    _claimed[hostElement] = true;
  }

  @override
  void componentCreated(ComponentRef<Object?> ref) {
    final host = ref.hostElement;
    _hosts[host] = true;
    if (_claimed[host] != true) return;
    if (dom.hasAttribute(host, skipHydrationAttrNameLowerCase)) {
      // Rendered from scratch (Angular's `enterSkipHydrationBlock` and
      // `clearElementContents`).
      componentsSkippedHydration++;
      if (ngDevModeEnabled) {
        debug.debugRecordHydration(
            renderer, host, const debug.DebugHydrationInfo(debug.DebugHydrationStatus.skipped));
      }
      renderer.clearChildren(host);
      return;
    }
    final ngh = dom.getAttribute(host, nghAttrName);
    if (ngh == null) {
      // No annotation (e.g. the server did not render this component):
      // render it from scratch.
      renderer.clearChildren(host);
      return;
    }
    Map<String, Object?> data = const {};
    // An empty `ngh` attribute means that no annotation is needed.
    if (ngh.isNotEmpty) {
      final index = int.tryParse(ngh);
      final serialized = index == null || index >= serializedViews.length ? null : serializedViews[index];
      if (serialized is! Map<String, Object?>) {
        throw HydrationMismatchError(
            502, 'Unable to retrieve hydration info from the TransferState (`ngh="$ngh"` on <${dom.tagName(host)}>).');
      }
      data = serialized;
    }
    // The data was retrieved: Angular clears the attribute.
    renderer.removeAttribute(host, nghAttrName);
    _pending[ref.componentView] = DehydratedView(data, dom.firstChild(host))..parent = host;
    _pendingCount++;
    hydratedComponents++;
  }

  @override
  void containerCreated(ViewContainer container) {
    for (final anchor in container.branchAnchors ?? [container.anchor]) {
      final segment = _segments[anchor];
      if (segment == null) continue;
      _segments[anchor] = null;
      final views = segment.locateViews(dom, dom.parentNode(anchor));
      if (views.isEmpty) continue;
      // Only the active branch has a view.
      _dehydrated[container] = views;
      containersWithDehydratedViews.add(container);
    }
  }

  @override
  void prepareView(ViewContainer container, View view) {
    if (view is ComponentHostView) {
      // The host element was claimed by [claimComponentHost].
      if (_claimed[view.ref.hostElement] == true) {
        _hydrated[view] = true;
        _hydratedCount++;
      }
      return;
    }
    if (containersWithDehydratedViews.isEmpty) return;
    final views = _dehydrated[container];
    if (views == null || views.isEmpty) return;
    final key = hydrationTemplateKey(container, view, _templateId);
    final match = key == null ? null : _takeMatchingView(container, views, key);
    if (match != null) {
      _pending[view] = match;
      _pendingCount++;
    }
  }

  static String? _templateId(TemplateRef<Object?> ref) => ref.ssrId;

  /// Port of `findMatchingDehydratedViewImpl`: the first server-rendered
  /// view of the container if it has the template [key]; otherwise the
  /// server-rendered views are removed (the content differs from the
  /// server's).
  DehydratedView? _takeMatchingView(ViewContainer container, List<DehydratedView> views, String key) {
    if (views.first.templateId == key) return views.removeAt(0);
    removeDehydratedViews(container);
    return null;
  }

  @override
  bool takeHydrated(View view) {
    if (_hydratedCount == 0 || _hydrated[view] != true) return false;
    _hydrated[view] = null;
    _hydratedCount--;
    return true;
  }

  @override
  Object? claimComponentHost(ViewContainer container, ComponentDef<Object?> def) {
    final views = _dehydrated[container];
    if (views == null || views.isEmpty) return null;
    final match = _takeMatchingView(container, views, '$componentTemplateIdPrefix${def.id}');
    final host = match?.firstChild;
    if (host == null) return null;
    _claimed[host] = true;
    return host;
  }

  @override
  ViewContainer? locateElementContainer(View view, Object element) {
    final segment = _elementSegments[element];
    if (segment == null) return null;
    _elementSegments[element] = null;
    final anchor = segment.anchor;
    if (anchor == null) return null;
    _segments[anchor] = segment;
    return ViewContainer(view, anchor);
  }

  @override
  void templateRefCreated(TemplateRef<Object?> templateRef) {
    if (_activeSessions == 0) return;
    final session = _sessions[templateRef.declarationView];
    final anchor = templateRef.elementRef?.nativeElement;
    if (session == null || anchor == null) return;
    final index = session.cursor.nodes.lastIndexOf(anchor);
    if (index >= 0) templateRef.ssrId = session.dehydrated.templateIdAt(index);
  }

  @override
  List<DehydratedView>? dehydratedViews(ViewContainer container) => _dehydrated[container];

  @override
  void removeDehydratedViews(ViewContainer container, {bool all = false}) {
    final views = _dehydrated[container];
    if (views == null) return;
    final retained = <DehydratedView>[];
    for (final view in views) {
      // `@defer` blocks with hydrate triggers keep their content until they
      // are hydrated.
      if (!all && view.deferBlockId != null) {
        retained.add(view);
      } else {
        removeDehydratedView(view);
      }
    }
    _dehydrated[container] = retained;
  }

  /// Removes the DOM nodes of a server-rendered view (Angular's
  /// `removeDehydratedView`).
  void removeDehydratedView(DehydratedView view) {
    var node = view.firstChild;
    for (var i = 0; i < view.numRootNodes && node != null; i++) {
      final next = dom.nextSibling(node);
      renderer.removeChild(dom.parentNode(node), node);
      node = next;
    }
    dehydratedViewsRemoved++;
  }

  @override
  void listen(View view, Object target, String eventName, void Function(DomEvent event) listener) {
    final stash = stashListener;
    if (stash == null || !dom.isElement(target) || !dom.hasAttribute(target, 'jsaction')) return;
    stash(target, eventName, listener);
  }

  // Without `withI18nSupport()`, the server skips the hydration of the
  // components using i18n blocks (`ngSkipHydration`): their views are created
  // from scratch.
  @override
  void i18nBlockCreated(View view, HydratableI18nBlock block) {
    if (_activeSessions == 0) return;
    final session = _sessions[view];
    if (session == null) return;
    final index = session.i18nBlocks++;
    final cases = session.dehydrated.data[i18nDataKey] as List<Object?>?;
    if (cases == null) return;
    block.claimIcuCases(dom, [for (final icu in cases[index]! as List<Object?>) (icu as num?)?.toInt()]);
  }

  /// Removes the server-rendered views no view claimed, once the application
  /// is stable (Angular's `cleanupDehydratedViews`). Views of `@defer`
  /// blocks with hydrate triggers are kept.
  void cleanup() {
    for (final container in List<ViewContainer>.of(containersWithDehydratedViews)) {
      final views = _dehydrated[container];
      if (views == null || views.isEmpty) {
        containersWithDehydratedViews.remove(container);
        continue;
      }
      if (container.hostView.destroyed) {
        _dehydrated[container] = null;
        containersWithDehydratedViews.remove(container);
        continue;
      }
      removeDehydratedViews(container);
      if (_dehydrated[container]!.isEmpty) containersWithDehydratedViews.remove(container);
    }
  }

  /// Restores the text nodes the HTML serialization lost (Angular's
  /// `processTextNodeMarkersBeforeHydration`): empty text nodes, and the
  /// boundaries of adjacent text nodes.
  void processTextNodeMarkersBeforeHydration(Object root) {
    for (final comment in dom.comments(root)) {
      final content = dom.nodeValue(comment);
      if (content == TextNodeMarker.emptyNode) {
        final parent = dom.parentNode(comment);
        if (parent != null) renderer.insertBefore(parent, renderer.createText(''), comment);
        renderer.removeChild(parent, comment);
      } else if (content == TextNodeMarker.separator) {
        renderer.removeChild(dom.parentNode(comment), comment);
      }
    }
  }

  // ----- claiming ------------------------------------------------------------

  Object _claim(_Session session, int nodeType, String? tagName, Object Function() create) {
    final cursor = session.cursor;
    final dehydrated = session.dehydrated;
    final index = cursor.nextIndex;
    if (dehydrated.disconnectedNodes.contains(index)) {
      // Not in the DOM on the server either (e.g. content no slot projects).
      final node = create();
      cursor.skip(node);
      return node;
    }
    final path = dehydrated.pathTo(index);
    final head = path != null ? cursor.navigate(path) : cursor.predict();
    final node = cursor.accept(head, nodeType);
    if (node == null || dom.nodeType(node) != nodeType || (tagName != null && dom.tagName(node) != tagName)) {
      throw _mismatch(session.view, index, nodeType, tagName, node);
    }
    if (nodeType == DomNodeType.element) {
      _claimed[node] = true;
      if (ngDevModeEnabled) {
        debug.debugRecordHydration(
            renderer, node, const debug.DebugHydrationInfo(debug.DebugHydrationStatus.hydrated));
      }
    }
    hydratedNodes++;
    return node;
  }

  HydrationMismatchError _mismatch(View view, int index, int nodeType, String? tagName, Object? found) {
    String describe(int type, String? tag) => switch (type) {
          DomNodeType.element => '<$tag>',
          DomNodeType.text => 'a text node',
          DomNodeType.comment => 'a comment node',
          _ => 'a node',
        };
    final expected = describe(nodeType, tagName);
    final actual = found == null
        ? 'no node'
        : describe(dom.nodeType(found), dom.nodeType(found) == DomNodeType.element ? dom.tagName(found) : null);
    if (ngDevModeEnabled) {
      debug.debugRecordHydrationMismatch(renderer, debug.debugComponentOfView(view)?.hostElement,
          expected: expected, actual: actual);
    }
    return HydrationMismatchError(
        500,
        'During hydration Angular expected $expected but found $actual '
        '(node #$index of ${view.runtimeType}). To fix this problem: check whether the DOM is '
        'manipulated outside of Angular (directly or by a third-party library), and that the '
        'server and the browser render the same content. The component can be excluded from '
        'hydration with the `ngSkipHydration` attribute on its host element.');
  }
}

/// A view claiming server-rendered nodes.
class _Session {
  _Session(this.hydration, this.view, this.dehydrated, this.cursor) {
    renderer = _ClaimingRenderer(this, view.renderer);
  }

  final ClientHydration hydration;
  final View view;
  final DehydratedView dehydrated;
  final HydrationCursor cursor;
  late final Renderer renderer;

  /// The number of i18n blocks the view created.
  int i18nBlocks = 0;
}

/// The node renderer of a view claiming server-rendered nodes: template
/// nodes are located in the DOM, and are already attached.
class _ClaimingRenderer extends DelegatingRenderer {
  _ClaimingRenderer(this.session, super.delegate);

  final _Session session;

  @override
  Object createElement(String name, [String? namespace]) => session.hydration._claim(
      session, DomNodeType.element, name.toLowerCase(), () => delegate.createElement(name, namespace));

  @override
  Object createText(String value) =>
      session.hydration._claim(session, DomNodeType.text, null, () => delegate.createText(value));

  @override
  Object createComment(String value) =>
      session.hydration._claim(session, DomNodeType.comment, null, () => delegate.createComment(value));

  @override
  void appendChild(Object parent, Object newChild) {
    // Claimed nodes are in place.
    if (session.hydration.dom.parentNode(newChild) != null) return;
    delegate.appendChild(parent, newChild);
  }
}
