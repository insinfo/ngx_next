// Port of angular/packages/core/src/render3/node_animations.ts and of the
// animation parts of node_manipulation.ts (`applyToElementOrContainer`'s
// Insert and Detach actions): the runtime that queues the enter animations
// of inserted views and defers the removal of detached nodes until their
// leave animations completed.
//
// Angular walks TNodes. ngx views know their root nodes (native nodes and
// containers) and the nodes registered by the animate instructions, so
// "descendant of the node being removed, in the same template" is DOM
// containment among the nodes registered with the view.
import '../view/view.dart';
import 'interfaces.dart';
import 'longest_animation.dart';
import 'platform.dart';
import 'queue.dart';
import 'utils.dart';

NodeAnimationRuntime? _runtime;

/// Switches the animation runtime on. The `animate.enter` and
/// `animate.leave` instructions call it before they record the first
/// animation of a view; until then view insertion and removal pay nothing.
void enableAnimationRuntimeSupport() {
  viewNodeAnimations ??= _runtime ??= NodeAnimationRuntime._();
}

/// Switches the detach tracking on. Only the `animate.leave` instructions
/// call it: an enter animation has nothing to carry across a detach.
void enableViewDetachAnimationsSupport() {
  enableAnimationRuntimeSupport();
  _runtime!._detachSupport = true;
}

/// Resets the switches, for tests checking what an application without
/// animate bindings gets.
void resetAnimationRuntimeSupportForTests() {
  if (identical(viewNodeAnimations, _runtime)) viewNodeAnimations = null;
  _runtime = null;
}

/// The leave animations of a node, with the node.
class _LeaveEntry {
  _LeaveEntry(this.data, this.element);
  final ViewAnimationData data;
  final Object element;
}

/// The [ViewNodeAnimations] installed by [enableAnimationRuntimeSupport].
class NodeAnimationRuntime implements ViewNodeAnimations {
  NodeAnimationRuntime._();

  bool _detachSupport = false;

  /// The application's queue, or null once its injector was destroyed
  /// (Angular catches the error of `injector.get(ANIMATION_QUEUE)`).
  static AnimationQueue? _queueOf(View view) {
    try {
      return view.injector.get<AnimationQueue>(ANIMATION_QUEUE);
    } on Object {
      return null;
    }
  }

  static bool _same(Object a, Object b) => identical(a, b) || a == b;

  /// Whether [node] is the host element of [view], a component view
  /// inserted on its own (`ViewContainerRef.createComponent`): Angular
  /// handles it in the host's LView, which holds the host node only.
  static bool _isComponentRoot(View view, Object node) => view is ComponentView && _same(view.hostElement, node);

  // ----- registrations of a view -----

  /// The animation data holding the animations of [node], a node of
  /// [view]: the view's own, or for the host element of a child component
  /// the component view's (host bindings register with it, while Angular
  /// runs them in the parent LView).
  static ViewAnimationData? _dataOf(View view, Object node) {
    final own = view.animationData;
    if (own != null && (own.leave?.containsKey(node) ?? false)) return own;
    if (own != null && (own.enter?.containsKey(node) ?? false)) return own;
    for (final c in view.debugComponents) {
      if (_same(c.hostElement, node)) return c.componentView.animationData;
    }
    return own;
  }

  /// Calls [f] for each node of [view]'s template with leave animations:
  /// its elements, and the host elements of the child components it
  /// declares.
  static void _forEachLeave(View view, void Function(ViewAnimationData data, Object element) f) {
    final data = view.animationData;
    final leave = data?.leave;
    if (leave != null) {
      for (final el in List<Object>.of(leave.keys)) {
        f(data!, el);
      }
    }
    for (final c in view.debugComponents) {
      final hostData = c.componentView.animationData;
      if (hostData?.leave?.containsKey(c.hostElement) ?? false) f(hostData!, c.hostElement);
    }
  }

  static bool _hasLeave(View view) {
    if (view.animationData?.leave?.isNotEmpty ?? false) return true;
    for (final c in view.debugComponents) {
      if (c.componentView.animationData?.leave?.containsKey(c.hostElement) ?? false) return true;
    }
    return false;
  }

  /// The template node key of [node] when it has leave animations.
  static Object? _leaveKeyOf(View view, Object node) {
    final data = _dataOf(view, node);
    if (data == null || !(data.leave?.containsKey(node) ?? false)) return null;
    return data.leaveNodeKeys?[node];
  }

  /// Whether [ancestor] is [node] or contains it.
  static bool _contains(View view, Object ancestor, Object node) {
    final renderer = view.renderer;
    Object? n = node;
    while (n != null) {
      if (_same(n, ancestor)) return true;
      n = renderer.parentNode(n);
    }
    return false;
  }

  // ----- insertion (Angular's Insert action) -----

  @override
  void viewInserted(View view) {
    for (final root in view.rootNodes) {
      final item = viewRootItem(view, root);
      if (item is ViewContainer) {
        for (final v in item.views) {
          viewInserted(v);
        }
        continue;
      }
      final data = _dataOf(view, item);
      if (data == null) continue;
      final queue = _queueOf(view);
      if (queue == null) continue;
      final platform = queue.platform;
      final key = _leaveKeyOf(view, item);
      if (key != null) cancelLeavingNodes(platform, key, item, view);
      // Port of `maybeQueueEnterAnimation`: Angular queues the whole enter
      // map of the LView (the queue deduplicates the functions).
      final enter = data.enter;
      if (enter != null && enter.containsKey(item) && !(platform.stateOf(item)?.reused ?? false)) {
        queueEnterAnimations(queue, enter);
      }
    }
  }

  // ----- removal (Angular's Detach action) -----

  @override
  void removeViewNodes(View view) {
    for (final root in view.rootNodes) {
      final item = viewRootItem(view, root);
      if (item is ViewContainer) {
        // Port of `applyContainer`: the anchor waits for the leave
        // animations of the container's views, which are detached next.
        _detachNode(view, item.anchor);
        for (final v in List<View>.of(item.views)) {
          removeViewNodes(v);
        }
      } else {
        _detachNode(view, item);
      }
    }
    // TODO(animations): nodes projected at the root of an embedded view
    // (`<ng-content>` as root node) belong to the declaring view; Angular
    // runs their leave animations with the projection's parent LView.
  }

  void _detachNode(View view, Object node) {
    final renderer = view.renderer;
    final data = _dataOf(view, node);
    NativeAnimationPlatform? platform;
    if (data != null) {
      platform = _queueOf(view)?.platform;
      final key = _leaveKeyOf(view, node);
      if (platform != null && key != null) trackLeavingNodes(platform, key, node, view);
      platform?.stateOf(node)?.reused = false;
    }
    _runLeaveAnimationsWithCallback(view, node, (bool nodeHasLeaveAnimations) {
      final state = platform?.stateOf(node);
      if (state != null && state.reused) {
        state.reused = false;
        return;
      }
      // `nodeHasLeaveAnimations` tells the renderer the leave animations
      // ran, so the node must be removed synchronously.
      renderer.removeChild(renderer.parentNode(node), node, nodeHasLeaveAnimations);
    });
  }

  void _runLeaveAnimationsWithCallback(View view, Object node, void Function(bool) callback) {
    final componentRoot = _isComponentRoot(view, node);
    final data = _dataOf(view, node);
    // Fast path: nothing registered with the view nor nested views that
    // could have animations.
    if (data == null && !_hasNestedCandidates(view)) return callback(false);
    final animationQueue = _queueOf(view);
    if (animationQueue == null) {
      _clearTrackedLeavingNode(view, node);
      return callback(false);
    }
    final enterOfNode = data?.enter?[node];
    if (enterOfNode != null) removeAnimationsFromQueue(animationQueue, enterOfNode.animateFns);
    final nodesWithExitAnimations = _aggregateDescendantAnimations(view, node, componentRoot);
    if (nodesWithExitAnimations.isEmpty && (componentRoot || !_hasNestedViewAnimations(view, node))) {
      return callback(false);
    }
    final animations = view.animationData ??= ViewAnimationData();
    allLeavingAnimations.add(view);
    addToAnimationQueue(
        animationQueue,
        [() => _executeLeaveAnimations(view, node, animations, nodesWithExitAnimations, componentRoot, callback)],
        animations);
  }

  static bool _hasNestedCandidates(View view) {
    if (view.debugComponents.isNotEmpty) return true;
    for (final c in view.debugContainers) {
      if (c.views.isNotEmpty) return true;
    }
    return false;
  }

  /// The nodes of [view]'s template with leave animations that are [node]
  /// or inside it: they are removed with it, so their animations run first.
  /// Animations of embedded views are collected separately by
  /// [_collectNestedViewAnimations].
  static List<_LeaveEntry> _aggregateDescendantAnimations(View view, Object node, bool componentRoot) {
    final out = <_LeaveEntry>[];
    if (componentRoot) {
      final data = view.animationData;
      if (data?.leave?.containsKey(node) ?? false) out.add(_LeaveEntry(data!, node));
      return out;
    }
    _forEachLeave(view, (data, el) {
      if (_contains(view, node, el)) out.add(_LeaveEntry(data, el));
    });
    return out;
  }

  void _executeLeaveAnimations(View view, Object node, ViewAnimationData animations,
      List<_LeaveEntry> nodesWithExitAnimations, bool componentRoot, void Function(bool) callback) {
    // The data may have changed between queueing and execution.
    final runningAnimations = <Future<void>>[];
    for (final entry in nodesWithExitAnimations) {
      final current = entry.data.leave?[entry.element];
      if (current == null) continue;
      for (final animationFn in List<RunLeaveAnimationFn>.of(current.animateFns)) {
        runningAnimations.add(animationFn().future);
      }
    }
    animations.detachedLeaveAnimationFns = null;
    // Also the animations of nested views.
    if (!componentRoot) _collectNestedViewAnimations(view, node, runningAnimations);
    if (runningAnimations.isNotEmpty) {
      final prevRunning = animations.running;
      if (prevRunning != null) runningAnimations.add(prevRunning);
      final running = animations.running = _allSettled(runningAnimations);
      running.then((_) {
        // Another animation started meanwhile is responsible for the flag
        // then.
        if (identical(animations.running, running)) {
          animations.running = null;
          allLeavingAnimations.remove(view);
        }
        _clearTrackedLeavingNode(view, node);
        callback(true);
      });
    } else {
      allLeavingAnimations.remove(view);
      _clearTrackedLeavingNode(view, node);
      callback(false);
    }
  }

  /// Angular's `Promise.allSettled`.
  static Future<void> _allSettled(List<Future<void>> futures) =>
      Future.wait<void>([for (final f in futures) f.then<void>((_) {}, onError: (Object _) {})]);

  /// The containers of [view] whose anchor is [node] or inside it.
  static Iterable<ViewContainer> _containersUnder(View view, Object node) sync* {
    for (final c in view.debugContainers) {
      if (_contains(view, node, c.anchor)) yield c;
    }
  }

  /// Whether embedded views of containers under [node] (not child
  /// components) have leave animations, without running them.
  static bool _hasNestedViewAnimations(View view, Object node) {
    for (final c in _containersUnder(view, node)) {
      for (final sub in c.views) {
        if (sub is EmbeddedView && _hasViewLeaveAnimations(sub)) return true;
      }
    }
    return false;
  }

  static bool _hasViewLeaveAnimations(View view) {
    if (_hasLeave(view)) return true;
    for (final c in view.debugContainers) {
      for (final sub in c.views) {
        if (sub is EmbeddedView && _hasViewLeaveAnimations(sub)) return true;
      }
    }
    return false;
  }

  /// Runs the leave animations of the embedded views of containers under
  /// [node]. Scoped to the current component template: child components
  /// are not entered.
  static void _collectNestedViewAnimations(View view, Object node, List<Future<void>> collected) {
    for (final c in List<ViewContainer>.of(_containersUnder(view, node))) {
      for (final sub in List<View>.of(c.views)) {
        if (sub is EmbeddedView) _collectAllViewLeaveAnimations(sub, collected);
      }
    }
  }

  static void _collectAllViewLeaveAnimations(View view, List<Future<void>> collected) {
    _forEachLeave(view, (data, el) {
      final nodeAnimations = data.leave?[el];
      if (nodeAnimations == null) return;
      for (final animationFn in List<RunLeaveAnimationFn>.of(nodeAnimations.animateFns)) {
        collected.add(animationFn().future);
      }
    });
    for (final c in List<ViewContainer>.of(view.debugContainers)) {
      for (final sub in List<View>.of(c.views)) {
        if (sub is EmbeddedView) _collectAllViewLeaveAnimations(sub, collected);
      }
    }
  }

  static void _clearTrackedLeavingNode(View view, Object node) {
    final key = _leaveKeyOf(view, node);
    if (key == null) return;
    final platform = _queueOf(view)?.platform;
    if (platform != null) clearLeavingNodes(platform, key, node);
  }

  // ----- detach and re-attach (`@for` moves) -----

  @override
  void initViewDetach(View view) {
    if (!_detachSupport) return;
    (view.animationData ??= ViewAnimationData()).detachedLeaveAnimationFns = [];
    for (final c in view.debugContainers) {
      for (final sub in c.views) {
        if (sub is EmbeddedView) initViewDetach(sub);
      }
    }
  }

  @override
  void clearViewDetach(View view) {
    if (!_detachSupport) return;
    final animations = view.animationData;
    if (animations != null) {
      final fns = animations.detachedLeaveAnimationFns;
      if (fns != null && fns.isNotEmpty) {
        final queue = _queueOf(view);
        if (queue != null) removeFromAnimationQueue(queue, animations);
        allLeavingAnimations.remove(view);
      }
      animations.detachedLeaveAnimationFns = null;
    }
    for (final c in view.debugContainers) {
      for (final sub in c.views) {
        if (sub is EmbeddedView) clearViewDetach(sub);
      }
    }
  }
}
