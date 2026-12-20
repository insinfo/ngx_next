// Locating the nodes of a view in its server-rendered DOM segment. Plays
// the role of angular/packages/core/src/hydration/node_lookup_utils.ts
// (`locateNextRNode`, `siblingAfter`, `navigateToNode`, `calcPathBetween`)
// and of the segment-head bookkeeping of the container / element container
// instructions (`locateOrCreateContainerAnchorImpl`,
// `locateOrCreateElementContainerNode`, `locateDehydratedViewsInContainer`).
//
// Angular derives the location of a node from its static TNode (previous
// sibling or parent). Compiled ngx views have no such structure at runtime:
// nodes are identified by their creation index, and their location is
// predicted by a pre-order walk of the view's DOM segment that skips the
// nodes the view does not own (component views, content projected into the
// view's component, views of containers). The server runs the very same
// walk over its DOM when it annotates a view and serializes a path for each
// node the walk would not find (`n`), so the browser finds every node,
// whatever the template's shape. The walk only depends on data both sides
// have: the DOM (identical once text node markers are processed), the
// view's serialized data and the nodes located so far.
//
// TODO(hydration): nodes are compared with `identical`, which holds for the
// server DOM and dart2js but not for package:web wrappers under dart2wasm
// (see the node-keyed Expandos of ClientHydration); compare through
// HydrationDom to support wasm.
import 'dom.dart';
import 'interfaces.dart';

/// A server-rendered container located by a [HydrationCursor]: its views
/// start at [viewsStart].
class ContainerSegment {
  ContainerSegment(this.viewsStart, this.views, this.anchor);

  /// First node of the container's first view (or the anchor when empty).
  final Object? viewsStart;

  /// The serialized views.
  final List<Map<String, Object?>> views;

  /// The anchor comment of the container.
  final Object? anchor;

  /// The dehydrated views of the container, in order (Angular's
  /// `locateDehydratedViewsInContainer`).
  List<DehydratedView> locateViews(HydrationDom dom, Object? parent) {
    final out = <DehydratedView>[];
    var current = viewsStart;
    for (final data in views) {
      final count = (data[multiplierKey] as num?)?.toInt() ?? 1;
      final rootNodes = (data[numRootNodesKey] as num?)?.toInt() ?? 0;
      for (var i = 0; i < count; i++) {
        final view = DehydratedView(data, null)..parent = parent;
        if (rootNodes > 0) {
          view.firstChild = current;
          current = siblingAfter(dom, rootNodes, current);
        }
        out.add(view);
      }
    }
    return out;
  }
}

/// Walks the DOM segment of a view, in the creation order of its nodes.
class HydrationCursor {
  HydrationCursor(this.dom, this.data,
      {required this.parent, required this.start, required this.isHost, Set<Object>? projected})
      : _projected = projected;

  final HydrationDom dom;

  /// The serialized view.
  final Map<String, Object?> data;

  /// The parent node of the view's segment (the host element of component
  /// views, the parent of the container's anchor for embedded views).
  final Object? parent;

  /// The first node of the segment.
  final Object? start;

  /// Whether an element hosts a component: the walk does not enter it (the
  /// component's view owns its content).
  final bool Function(Object element) isHost;

  /// Nodes projected into the view's component (owned by another view):
  /// the walk steps over them.
  final Set<Object>? _projected;

  /// The located (or created) node of each creation index.
  final List<Object?> nodes = [];

  /// Called for each located container anchored at a comment of the view.
  void Function(Object anchor, ContainerSegment segment)? onContainer;

  /// Called for each located container of a `ViewContainerRef` injected on
  /// an element of the view.
  void Function(Object element, ContainerSegment segment)? onElementContainer;

  Object? _last;
  Object? _override;
  bool _hasOverride = false;
  Map<Object, int>? _skipAfter;

  int get nextIndex => nodes.length;

  /// The predicted location of the next node: the next node of the segment
  /// in document order that the view owns, or null.
  Object? predict() {
    if (_hasOverride) {
      _hasOverride = false;
      return _visible(_override);
    }
    final last = _last;
    if (last == null) return _visible(start);
    return _advance(last);
  }

  /// Records a node that was not located (created instead).
  void skip(Object node) => nodes.add(node);

  /// Records the node found at [head] for the next creation index and
  /// returns it. For a container anchor (or an `<ng-container>` anchor),
  /// [head] is the first node of its segment: the anchor follows the
  /// container's content and views.
  Object? accept(Object? head, int nodeType) {
    final index = nodes.length;
    var node = head;
    if (nodeType == DomNodeType.comment) {
      final elementContainerSize = _intEntry(elementContainersKey, index);
      final views = _viewsEntry(index);
      if (elementContainerSize != null || views != null) {
        final viewsStart = siblingAfter(dom, elementContainerSize ?? 0, head);
        final size = views == null ? 0 : serializedContainerSize(views);
        node = siblingAfter(dom, size, viewsStart);
        if (views != null && node != null) onContainer?.call(node, ContainerSegment(viewsStart, views, node));
        if (elementContainerSize != null && elementContainerSize > 0) {
          // The children of the <ng-container> come next, then the walk
          // continues after the anchor.
          _override = head;
          _hasOverride = true;
          final lastChildRoot = siblingAfter(dom, elementContainerSize - 1, head);
          if (lastChildRoot != null) _addSkip(lastChildRoot, size + 1);
        }
      }
    } else if (nodeType == DomNodeType.element && head != null) {
      final views = _viewsEntry(index);
      if (views != null) {
        // A ViewContainerRef on the element: its views and anchor follow
        // the element.
        final viewsStart = dom.nextSibling(head);
        final size = serializedContainerSize(views);
        onElementContainer?.call(head, ContainerSegment(viewsStart, views, siblingAfter(dom, size, viewsStart)));
        _addSkip(head, size + 1);
      }
    }
    nodes.add(node);
    if (node != null) _last = node;
    return node;
  }

  /// The number of nodes between the head of the segment of the node with
  /// creation index [index] and the node itself (see [accept]).
  int headOffset(int index, int nodeType) {
    if (nodeType != DomNodeType.comment) return 0;
    final elementContainerSize = _intEntry(elementContainersKey, index) ?? 0;
    final views = _viewsEntry(index);
    return elementContainerSize + (views == null ? 0 : serializedContainerSize(views));
  }

  /// Follows a serialized path (see [computePath]).
  Object? navigate(String path) {
    // The path replaces the prediction.
    _hasOverride = false;
    final dot = path.indexOf('.');
    final ref = path.substring(0, dot);
    Object? node = ref == referenceNodeSegment ? start : nodes[int.parse(ref)];
    var i = dot + 1;
    while (i < path.length && node != null) {
      var count = 0;
      var c = path.codeUnitAt(i);
      while (c >= 0x30 && c <= 0x39) {
        count = count * 10 + c - 0x30;
        c = path.codeUnitAt(++i);
      }
      if (count == 0) count = 1;
      final step = path[i++];
      for (var j = 0; j < count && node != null; j++) {
        node = step == navigationStepFirstChild ? dom.firstChild(node) : dom.nextSibling(node);
      }
    }
    return node;
  }

  /// The path from a located node (or the segment start) to [target], or
  /// null when [target] is not under the segment (server side).
  String? computePath(Object target) {
    // The closest located ancestor of the target.
    final located = Set<Object>.identity();
    for (final n in nodes) {
      if (n != null) located.add(n);
    }
    final chain = <Object>[];
    Object? current = target;
    while (current != null) {
      if (!identical(current, target) && located.contains(current)) {
        return '${_indexOfNode(current)}.${_steps(chain.reversed.toList())}';
      }
      final p = dom.parentNode(current);
      final s = start;
      if (s != null && identical(p, dom.parentNode(s))) {
        // At the level of the segment start: count siblings from it.
        var offset = 0;
        Object? n = s;
        while (n != null && !identical(n, current)) {
          n = dom.nextSibling(n);
          offset++;
        }
        if (n == null) return null;
        final steps = _steps(chain.reversed.toList());
        return '$referenceNodeSegment.${offset == 0 ? '' : offset == 1 ? 'n' : '${offset}n'}$steps';
      }
      chain.add(current);
      current = p;
    }
    return null;
  }

  int _indexOfNode(Object node) {
    for (var i = nodes.length - 1; i >= 0; i--) {
      if (identical(nodes[i], node)) return i;
    }
    return -1;
  }

  /// Steps from the parent of `chain.first` down to `chain.last`.
  String _steps(List<Object> chain) {
    final b = StringBuffer();
    for (final node in chain) {
      b.write(navigationStepFirstChild);
      var index = 0;
      Object? n = dom.firstChild(dom.parentNode(node)!);
      while (n != null && !identical(n, node)) {
        n = dom.nextSibling(n);
        index++;
      }
      if (index == 1) b.write(navigationStepNextSibling);
      if (index > 1) b.write('$index$navigationStepNextSibling');
    }
    return b.toString();
  }

  // ----- the walk -----

  Object? _advance(Object node) {
    if (dom.nodeType(node) == DomNodeType.element && !isHost(node)) {
      final child = _visible(dom.firstChild(node));
      if (child != null) return child;
    }
    var current = node;
    while (true) {
      final sibling = _visible(_nextSibling(current));
      if (sibling != null) return sibling;
      final p = dom.parentNode(current);
      if (p == null || identical(p, parent)) return null;
      current = p;
    }
  }

  Object? _visible(Object? node) {
    final projected = _projected;
    if (projected == null) return node;
    var current = node;
    while (current != null && projected.contains(current)) {
      current = _nextSibling(current);
    }
    return current;
  }

  Object? _nextSibling(Object node) {
    final skips = _skipAfter;
    var next = dom.nextSibling(node);
    if (skips == null) return next;
    var remaining = skips[node] ?? 0;
    while (remaining > 0 && next != null) {
      remaining--;
      remaining += skips[next] ?? 0;
      next = dom.nextSibling(next);
    }
    return next;
  }

  void _addSkip(Object node, int count) {
    final skips = _skipAfter ??= Map.identity();
    skips[node] = (skips[node] ?? 0) + count;
  }

  int? _intEntry(String key, int index) {
    final map = data[key] as Map<String, Object?>?;
    return (map?['$index'] as num?)?.toInt();
  }

  List<Map<String, Object?>>? _viewsEntry(int index) {
    final map = data[containersKey] as Map<String, Object?>?;
    return (map?['$index'] as List<Object?>?)?.cast<Map<String, Object?>>();
  }
}
