// Server side of hydration: records how views create their nodes while the
// application renders, then serializes the information the browser needs
// to claim the server-rendered DOM. Port of
// angular/packages/core/src/hydration/annotate.ts (annotateForHydration,
// serializeLView, serializeLContainer, text node markers, jsaction
// attributes of event replay).
import 'dart:convert' show jsonEncode;

import '../application_ref.dart' show ApplicationRef;
import '../defer/defer.dart' show DeferBlock;
import '../metadata.dart' show ViewEncapsulation;
import '../primitives/event_dispatch/event_dispatch_shared.dart' show isCaptureEventType, isEarlyEventType;
import '../render/renderer.dart';
import '../transfer_state.dart';
import '../view/control_flow.dart' show ComponentHostView, TemplateRef;
import '../view/view.dart';
import 'cursor.dart';
import 'delegating_renderer.dart';
import 'dom.dart';
import 'hooks.dart';
import 'interfaces.dart';
import 'views.dart';

/// The `jsaction` attribute (event replay).
const String jsactionAttribute = 'jsaction';

/// Events triggering `hydrate on hover` (Angular's `hoverEventNames`).
const List<String> hoverEventNames = ['mouseenter', 'mouseover', 'focusin'];

/// Events triggering `hydrate on interaction` (Angular's
/// `interactionEventNames`).
const List<String> interactionEventNames = ['click', 'keydown'];

/// Port of `convertHydrateTriggersToJsAction`.
List<String> convertHydrateTriggersToJsAction(Map<int, HydrateTriggerDetails?>? triggers) => [
      if (triggers != null && triggers.containsKey(DeferBlockTrigger.hover)) ...hoverEventNames,
      if (triggers != null && triggers.containsKey(DeferBlockTrigger.interaction)) ...interactionEventNames,
    ];

/// Records, while a server application renders, what [annotateForHydration]
/// needs: the nodes each view creates (in creation order), its containers,
/// templates, projections, components and DOM listeners.
class ServerHydration implements HydrationHooks {
  ServerHydration(this.dom, {this.i18nSupport = false});

  final HydrationDom dom;

  /// Whether the components using i18n blocks are hydrated.
  final bool i18nSupport;

  final Expando<List<Object>> _nodes = Expando('ngh-nodes');
  final Expando<List<ViewContainer>> _containers = Expando('ngh-containers');
  final Expando<Object> _containerElement = Expando('ngh-container-element');
  final Expando<List<TemplateRef<Object?>>> _templates = Expando('ngh-templates');
  final Expando<List<(int, List<Object>)>> _projections = Expando('ngh-projections');
  final Expando<List<(Object, String)>> _listeners = Expando('ngh-listeners');
  final Expando<ComponentRef<Object?>> _components = Expando('ngh-component');
  final Expando<bool> _i18nComponents = Expando('ngh-i18n');
  final Expando<List<HydratableI18nBlock>> _i18nBlocks = Expando('ngh-i18n-blocks');
  Object? _pendingContainerElement;

  /// The nodes [view] created, in creation order.
  List<Object> nodesOf(View view) => _nodes[view] ?? const [];

  /// The component hosted by [element], if any.
  ComponentRef<Object?>? componentAt(Object element) => _components[element];

  @override
  void createView(View view) => view.createView();

  @override
  Renderer nodeRenderer(View view) => _RecordingRenderer(_nodes[view] ??= [], view.renderer);

  @override
  bool projectNodes(View view, List<Object> items) {
    (_projections[view] ??= []).add((_nodes[view]?.length ?? 0, items));
    return false;
  }

  @override
  bool isHydratingElement(Object element) => false;

  @override
  void prepareRoot(Object hostElement) {}

  @override
  void componentCreated(ComponentRef<Object?> ref) => _components[ref.hostElement] = ref;

  @override
  void containerCreated(ViewContainer container) {
    (_containers[container.hostView] ??= []).add(container);
    final element = _pendingContainerElement;
    if (element != null) {
      _containerElement[container] = element;
      _pendingContainerElement = null;
    }
  }

  @override
  void prepareView(ViewContainer container, View view) {}

  @override
  bool takeHydrated(View view) => false;

  @override
  Object? claimComponentHost(ViewContainer container, ComponentDef<Object?> def) => null;

  @override
  ViewContainer? locateElementContainer(View view, Object element) {
    // The container created next is anchored after [element].
    _pendingContainerElement = element;
    return null;
  }

  @override
  void templateRefCreated(TemplateRef<Object?> templateRef) =>
      (_templates[templateRef.declarationView] ??= []).add(templateRef);

  @override
  List<DehydratedView>? dehydratedViews(ViewContainer container) => null;

  @override
  void removeDehydratedViews(ViewContainer container, {bool all = false}) {}

  @override
  void listen(View view, Object target, String eventName, void Function(DomEvent event) listener) {
    if (dom.isElement(target)) (_listeners[view] ??= []).add((target, eventName));
  }

  @override
  void i18nBlockCreated(View view, HydratableI18nBlock block) {
    if (i18nSupport) {
      (_i18nBlocks[view] ??= []).add(block);
      return;
    }
    final component = declaringComponentView(view)?.ref;
    if (component != null) _i18nComponents[component] = true;
  }

  /// Whether the template of [ref] rendered i18n blocks (Angular's
  /// `hasI18n`) that are not hydrated.
  bool hasI18n(ComponentRef<Object?> ref) => _i18nComponents[ref] ?? false;
}

/// Records the nodes a view creates.
class _RecordingRenderer extends DelegatingRenderer {
  _RecordingRenderer(this.nodes, super.delegate);

  final List<Object> nodes;

  @override
  Object createElement(String name, [String? namespace]) {
    final node = delegate.createElement(name, namespace);
    nodes.add(node);
    return node;
  }

  @override
  Object createText(String value) {
    final node = delegate.createText(value);
    nodes.add(node);
    return node;
  }

  @override
  Object createComment(String value) {
    final node = delegate.createComment(value);
    nodes.add(node);
    return node;
  }
}

/// Event types to replay, collected by [annotateForHydration].
class EventTypesToReplay {
  final Set<String> regular = {};
  final Set<String> capture = {};
  bool get isEmpty => regular.isEmpty && capture.isEmpty;
}

/// Port of `annotateForHydration`: serializes the hydration data of the
/// components of [app] into its `TransferState` and annotates the DOM
/// (`ngh` attributes, text node markers, `jsaction` attributes). Returns
/// the event types to replay.
EventTypesToReplay annotateForHydration(ApplicationRef app,
    {required bool incrementalHydration, required bool eventReplay}) {
  final renderer = app.renderer;
  final hooks = renderer.hydration;
  final dom = renderer.hydrationDom;
  final context = _HydrationContext(renderer, dom!, hooks! as ServerHydration,
      incrementalHydration: incrementalHydration, eventReplay: eventReplay);
  for (final component in app.components) {
    context.annotateComponent(component, null);
  }
  context.insertTextNodeMarkers();
  final transferState = app.injector.get<TransferState?>(TransferState, optional: true);
  if (transferState != null) {
    if (context.serializedViews.isNotEmpty) {
      transferState.set(makeStateKey<List<Object?>>(nghDataKey), context.serializedViews);
    }
    if (context.deferBlocks.isNotEmpty) {
      transferState.set(makeStateKey<Map<String, Object?>>(nghDeferBlocksKey), context.deferBlocks);
    }
  }
  return context.eventTypes;
}

class _HydrationContext {
  _HydrationContext(this.renderer, this.dom, this.hooks,
      {required this.incrementalHydration, required this.eventReplay});

  final Renderer renderer;
  final HydrationDom dom;
  final ServerHydration hooks;
  final bool incrementalHydration;
  final bool eventReplay;

  final List<Map<String, Object?>> serializedViews = [];
  final Map<String, int> _viewIndexes = {};
  final Map<String, Object?> deferBlocks = {};
  final EventTypesToReplay eventTypes = EventTypesToReplay();
  final Map<Object, String> _corruptedTextNodes = Map.identity();
  int _templateIds = 0;

  bool _isHost(Object element) => hooks.componentAt(element) != null;

  /// Hosts whose component is rendered from scratch in the browser.
  bool _isSkipHost(Object element) {
    if (!dom.isElement(element)) return false;
    if (dom.hasAttribute(element, skipHydrationAttrNameLowerCase)) return true;
    final component = hooks.componentAt(element);
    if (component == null) return false;
    if (hooks.hasI18n(component)) return true;
    final encapsulation = component.def.encapsulation;
    return encapsulation == ViewEncapsulation.shadowDom ||
        encapsulation == ViewEncapsulation.experimentalIsolatedShadowDom;
  }

  String _templateId(TemplateRef<Object?> ref) => ref.ssrId ??= 't${_templateIds++}';

  /// Port of `annotateComponentLViewForHydration` /
  /// `annotateHostElementForHydration`.
  void annotateComponent(ComponentRef<Object?> ref, String? parentDeferBlockId) {
    final host = ref.hostElement;
    if (dom.hasAttribute(host, skipHydrationAttrNameLowerCase)) return;
    // Components using i18n blocks (without `withI18nSupport()`) and Shadow
    // DOM components are not hydrated.
    if (_isSkipHost(host)) {
      renderer.setAttribute(host, skipHydrationAttrName, '');
      return;
    }
    final data = _serializeView(ref.componentView, parentDeferBlockId);
    final json = jsonEncode(data);
    final index = _viewIndexes.putIfAbsent(json, () {
      serializedViews.add(data);
      return serializedViews.length - 1;
    });
    renderer.setAttribute(host, nghAttrName, '$index');
  }

  /// Port of `serializeLView`.
  Map<String, Object?> _serializeView(View view, String? parentDeferBlockId) {
    final data = <String, Object?>{};
    final nodes = hooks.nodesOf(view);
    final indexOf = Map<Object, int>.identity();
    for (var i = 0; i < nodes.length; i++) {
      indexOf[nodes[i]] = i;
    }

    // Containers, by the creation index of their anchor (or element).
    final containers = <int, ViewContainer>{};
    for (final c in hooks._containers[view] ?? const <ViewContainer>[]) {
      final at = indexOf[hooks._containerElement[c] ?? c.anchor];
      if (at != null) containers[at] = c;
    }

    // The position of the nodes of the segment that the view does not
    // create, relative to the view's creation indexes: views of containers
    // are at their anchor, projected nodes where they were projected.
    final position = Map<Object, int>.identity()..addAll(indexOf);
    containers.forEach((at, c) {
      for (final v in c.views) {
        for (final n in _domSpan(v)) {
          position[n] = at;
        }
      }
      position[c.anchor] = at;
    });
    for (final (at, items) in hooks._projections[view] ?? const <(int, List<Object>)>[]) {
      for (final item in [
        for (final item in items) ...[item, if (elementContainerOf(item) case final container?) container]
      ]) {
        for (final n in collectNativeNodes(item)) {
          position[n] = at;
        }
        final current = item is ProjectedBranch ? item.current : item;
        if (current is ViewContainer) {
          for (final v in current.views) {
            for (final n in _domSpan(v)) {
              position[n] = at;
            }
          }
        }
      }
    }

    // The DOM segment of the view.
    final Object? parent;
    final Object? start;
    if (view is ComponentView<Object?>) {
      parent = view.hostElement;
      start = dom.firstChild(parent);
    } else {
      final roots = nativeRootNodes(view);
      start = roots.isEmpty ? null : roots.first;
      parent = start == null ? null : dom.parentNode(start);
    }

    // Element containers (`<ng-container>`): the number of root nodes of
    // their content, which precedes their anchor and container views.
    final elementContainers = <String, Object?>{};
    final serializedContainers = <String, Object?>{};
    for (var k = 0; k < nodes.length; k++) {
      final node = nodes[k];
      final container = containers[k];
      if (container != null) {
        serializedContainers['$k'] = _serializeContainer(container, parentDeferBlockId);
      }
      if (dom.nodeType(node) != DomNodeType.comment) continue;
      var size = 0;
      var sibling = dom.previousSibling(node);
      // The views of a container anchored at the comment precede it.
      if (container != null) {
        for (final v in container.views) {
          final span = _domSpan(v).length;
          for (var i = 0; i < span && sibling != null; i++) {
            sibling = dom.previousSibling(sibling);
          }
        }
      }
      while (sibling != null && (position[sibling] ?? -1) > k) {
        size++;
        sibling = dom.previousSibling(sibling);
      }
      if (size > 0) elementContainers['$k'] = size;
    }
    if (elementContainers.isNotEmpty) data[elementContainersKey] = elementContainers;
    if (serializedContainers.isNotEmpty) data[containersKey] = serializedContainers;

    // Templates declared by the view.
    final templates = <String, Object?>{};
    for (final ref in hooks._templates[view] ?? const <TemplateRef<Object?>>[]) {
      final anchor = ref.elementRef?.nativeElement;
      final at = anchor == null ? null : indexOf[anchor];
      if (at != null) templates['$at'] = _templateId(ref);
    }
    if (templates.isNotEmpty) data[templatesKey] = templates;

    // Nodes the browser creates (not in the DOM).
    final disconnected = <int>{};
    for (var k = 0; k < nodes.length; k++) {
      if (_isDisconnected(nodes[k], parent)) disconnected.add(k);
    }

    // Paths to the nodes the walk does not predict.
    final paths = <String, Object?>{};
    final cursor = HydrationCursor(dom, data,
        parent: parent, start: start, isHost: _isHost, projected: projectedNodesOf(view, dom, (_) => null));
    for (var k = 0; k < nodes.length; k++) {
      final node = nodes[k];
      if (disconnected.contains(k)) {
        cursor.skip(node);
        continue;
      }
      final type = dom.nodeType(node);
      var head = node;
      for (var i = cursor.headOffset(k, type); i > 0; i--) {
        head = dom.previousSibling(head)!;
      }
      if (!identical(cursor.predict(), head)) {
        final path = cursor.computePath(head);
        if (path == null) {
          disconnected.add(k);
          cursor.skip(node);
          continue;
        }
        paths['$k'] = path;
      }
      cursor.accept(head, type);
      if (type == DomNodeType.text) _processTextNode(node);
    }
    // The ICUs of the i18n blocks: the text nodes and anchors of the blocks
    // are nodes of the view.
    final i18nBlocks = hooks._i18nBlocks[view];
    if (i18nBlocks != null) {
      final cases = [for (final block in i18nBlocks) block.icuCases];
      if (cases.any((icus) => icus.any((index) => index != null))) data[i18nDataKey] = cases;
      for (final block in i18nBlocks) {
        block.icuTextNodes.forEach(_processTextNode);
      }
    }
    if (paths.isNotEmpty) data[nodesKey] = paths;
    if (disconnected.isNotEmpty) data[disconnectedNodesKey] = disconnected.toList()..sort();

    // Components created by the view.
    for (final node in nodes) {
      final component = hooks.componentAt(node);
      if (component != null && identical(component.parentView, view)) annotateComponent(component, parentDeferBlockId);
    }

    // Event replay: the DOM listeners of the view's elements.
    if (eventReplay) {
      final byElement = <Object, List<String>>{};
      for (final (element, eventName) in hooks._listeners[view] ?? const <(Object, String)>[]) {
        if (!isEarlyEventType(eventName)) continue;
        if (isCaptureEventType(eventName)) {
          eventTypes.capture.add(eventName);
        } else {
          eventTypes.regular.add(eventName);
        }
        (byElement[element] ??= []).add(eventName);
      }
      byElement.forEach((element, events) => _setJsActionAttributes(element, events, parentDeferBlockId));
    }
    return data;
  }

  /// Whether [node] is not in the DOM segment the browser hydrates: not in
  /// the document, or inside a component rendered from scratch.
  bool _isDisconnected(Object node, Object? parent) {
    if (!dom.isConnected(node)) return true;
    var current = dom.parentNode(node);
    while (current != null && !identical(current, parent)) {
      if (_isSkipHost(current)) return true;
      current = dom.parentNode(current);
    }
    return false;
  }

  /// The DOM nodes of [view]: from its first to its last native root node.
  List<Object> _domSpan(View view) {
    final roots = nativeRootNodes(view);
    if (roots.isEmpty) return const [];
    final last = roots.last;
    final out = <Object>[];
    Object? node = roots.first;
    while (node != null) {
      out.add(node);
      if (identical(node, last)) break;
      node = dom.nextSibling(node);
    }
    return out;
  }

  /// Port of `serializeLContainer`.
  List<Map<String, Object?>> _serializeContainer(ViewContainer container, String? parentDeferBlockId) {
    final views = <Map<String, Object?>>[];
    var lastJson = '';
    for (final view in container.views) {
      final key = hydrationTemplateKey(container, view, _templateId);
      final serialized = <String, Object?>{
        if (key != null) templateIdKey: key,
        numRootNodesKey: view is ComponentHostView ? 1 : _domSpan(view).length,
      };
      if (view is ComponentHostView) {
        annotateComponent(view.ref, parentDeferBlockId);
      } else {
        var blockId = parentDeferBlockId;
        var hydrateNever = false;
        if (container is DeferBlock) {
          final triggers = container.details.hydrateTriggers;
          if (incrementalHydration && triggers != null) {
            final deferBlockId = 'd${deferBlocks.length}';
            hydrateNever = triggers.containsKey(DeferBlockTrigger.never);
            final rootNodes = [for (final v in container.views) ..._domSpan(v)];
            deferBlocks[deferBlockId] = <String, Object?>{
              numRootNodesKey: rootNodes.length,
              deferBlockStateKey: container.state?.index,
              if (_serializeHydrateTriggers(triggers) case final t when t.isNotEmpty) deferHydrateTriggersKey: t,
              if (parentDeferBlockId != null) deferParentBlockIdKey: parentDeferBlockId,
            };
            // Port of `annotateDeferBlockAnchorForHydration`.
            renderer.setValue(container.anchor, 'ngh=$deferBlockId');
            if (!hydrateNever) _annotateDeferBlockRootNodesWithJsAction(triggers, rootNodes, deferBlockId);
            blockId = deferBlockId;
            serialized[deferBlockIdKey] = deferBlockId;
          }
          serialized[deferBlockStateKey] = container.state?.index;
        }
        if (!hydrateNever) serialized.addAll(_serializeView(view, blockId));
      }
      // Consecutive views with the same shape (e.g. `@for` items) are
      // serialized once, with a multiplier.
      final json = jsonEncode(serialized);
      if (views.isNotEmpty && json == lastJson) {
        final previous = views.last;
        previous[multiplierKey] = ((previous[multiplierKey] as int?) ?? 1) + 1;
      } else {
        lastJson = json;
        views.add(serialized);
      }
    }
    return views;
  }

  /// Port of `serializeHydrateTriggers`.
  static List<Object?> _serializeHydrateTriggers(Map<int, HydrateTriggerDetails?> triggers) => [
        for (final MapEntry(key: trigger, value: details) in triggers.entries)
          if (trigger == DeferBlockTrigger.idle ||
              trigger == DeferBlockTrigger.immediate ||
              trigger == DeferBlockTrigger.viewport ||
              trigger == DeferBlockTrigger.timer)
            if (details == null)
              trigger
            else if (trigger == DeferBlockTrigger.timer)
              {'trigger': trigger, 'delay': details.delay}
            else
              {'trigger': trigger, 'intersectionObserverOptions': details.intersectionObserverOptions},
      ];

  /// Port of `annotateDeferBlockRootNodesWithJsAction`.
  void _annotateDeferBlockRootNodesWithJsAction(
      Map<int, HydrateTriggerDetails?> triggers, List<Object> rootNodes, String deferBlockId) {
    final actions = convertHydrateTriggersToJsAction(triggers);
    if (actions.isEmpty) return;
    eventTypes.regular.addAll(actions);
    for (final node in rootNodes) {
      if (dom.nodeType(node) == DomNodeType.element) _setJsActionAttributes(node, actions, deferBlockId);
    }
  }

  /// Port of `setJSActionAttributes`.
  void _setJsActionAttributes(Object element, List<String> eventTypes, String? parentDeferBlockId) {
    if (eventTypes.isEmpty || !dom.isElement(element)) return;
    final existing = dom.getAttribute(element, jsactionAttribute);
    final parts = StringBuffer();
    for (final type in eventTypes) {
      if (existing == null || !existing.contains(type)) parts.write('$type:;');
    }
    renderer.setAttribute(element, jsactionAttribute, '${existing ?? ''}$parts');
    if (parentDeferBlockId != null && parts.isNotEmpty) {
      renderer.setAttribute(element, deferBlockSsrIdAttribute, parentDeferBlockId);
    }
  }

  /// Port of `processTextNodeBeforeSerialization`.
  void _processTextNode(Object text) {
    if (dom.nodeValue(text).isEmpty) {
      _corruptedTextNodes[text] = TextNodeMarker.emptyNode;
    } else {
      final next = dom.nextSibling(text);
      if (next != null && dom.nodeType(next) == DomNodeType.text) {
        _corruptedTextNodes[text] = TextNodeMarker.separator;
      }
    }
  }

  /// Port of `insertCorruptedTextNodeMarkers`.
  void insertTextNodeMarkers() {
    _corruptedTextNodes.forEach((text, marker) {
      final parent = dom.parentNode(text);
      if (parent != null) renderer.insertBefore(parent, renderer.createComment(marker), dom.nextSibling(text));
    });
  }
}
