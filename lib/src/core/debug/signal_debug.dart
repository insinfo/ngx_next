// Port of angular/packages/core/src/render3/util/signal_debug.ts and
// angular/packages/core/primitives/devtools/src/debug_signal_graph.ts.
import 'dart:async';

import '../di/injector.dart';
import '../signals/effect.dart' show EffectNodeDebug;
import '../signals/primitives/computed.dart' show ComputedNode, ComputedState;
import '../signals/primitives/graph.dart';
import '../signals/primitives/linked_signal.dart' show LinkedSignalNode;
import '../signals/primitives/signal.dart' show SignalNode;
import '../view/view.dart';
import 'framework_injector_profiler.dart';

/// A node of the debug signal graph (Angular's `DebugSignalGraphNode`).
class DebugSignalGraphNode {
  DebugSignalGraphNode({
    required this.kind,
    required this.id,
    required this.epoch,
    this.label,
    this.value,
    this.hasValue = false,
    this.debuggableFn,
    this.watched = false,
    this.error,
  });

  final ReactiveNodeKind kind;
  final String id;

  /// The node's value version.
  final int epoch;
  final String? label;

  /// The value of signals/computeds ([hasValue] tells whether there is one).
  final Object? value;
  final bool hasValue;

  /// Error cached by a computed whose last computation threw.
  final Object? error;

  /// The function behind the node (computation, effect body) or the
  /// component instance of a template consumer.
  final Object? debuggableFn;
  final bool watched;
}

/// An edge `consumer → producer` as indexes into the node list.
class DebugSignalGraphEdge {
  const DebugSignalGraphEdge(this.consumer, this.producer);
  final int consumer;
  final int producer;
}

class DebugSignalGraph {
  const DebugSignalGraph(this.nodes, this.edges);
  final List<DebugSignalGraphNode> nodes;
  final List<DebugSignalGraphEdge> edges;
}

final Expando<String> _ids = Expando<String>('ngxSignalDebugId');
final Map<String, WeakReference<ReactiveNode>> _nodesById = {};
final Map<String, _DebugWatchNode> _watches = {};
int _counter = 0;

String _idOf(ReactiveNode node) {
  var id = _ids[node];
  if (id == null) {
    id = '${++_counter}';
    _ids[node] = id;
    _nodesById[id] = WeakReference<ReactiveNode>(node);
  }
  return id;
}

bool _isWatched(String id) => _watches[id]?.destroyed == false;

/// The reactive node registered under debug [id], if still alive.
ReactiveNode? debugSignalNodeById(String id) => _nodesById[id]?.target;

DebugSignalGraphNode _describe(ReactiveNode node) {
  final id = _idOf(node);
  switch (node) {
    case SignalNode<Object?>():
      return DebugSignalGraphNode(
          kind: node.kind, id: id, epoch: node.version, label: node.debugName,
          value: node.value, hasValue: true, watched: _isWatched(id));
    case ComputedNode<Object?>():
      final ok = node.state == ComputedState.value;
      return DebugSignalGraphNode(
          kind: node.kind, id: id, epoch: node.version, label: node.debugName,
          value: ok ? node.value : null, hasValue: ok,
          error: node.state == ComputedState.errored ? node.error : null,
          debuggableFn: node.computation, watched: _isWatched(id));
    case LinkedSignalNode<Object?, Object?>():
      final ok = node.state == ComputedState.value;
      return DebugSignalGraphNode(
          kind: node.kind, id: id, epoch: node.version, label: node.debugName,
          value: ok ? node.value : null, hasValue: ok,
          error: node.state == ComputedState.errored ? node.error : null,
          debuggableFn: node.debugComputation, watched: _isWatched(id));
    default:
      return DebugSignalGraphNode(
          kind: node.kind, id: id, epoch: node.version, label: node.debugName,
          debuggableFn: node is EffectNodeDebug ? (node as EffectNodeDebug).userFn : null);
  }
}

Map<ReactiveNode, List<ReactiveNode>> _extract(Iterable<ReactiveNode> roots,
    [Map<ReactiveNode, List<ReactiveNode>>? into]) {
  final map = into ?? <ReactiveNode, List<ReactiveNode>>{};
  for (final node in roots) {
    if (map.containsKey(node)) continue;
    final producers = <ReactiveNode>[];
    for (var link = node.producers; link != null; link = link.nextProducer) {
      producers.add(link.producer);
    }
    map[node] = producers;
    _extract(producers, map);
  }
  return map;
}

DebugSignalGraph _toGraph(Map<ReactiveNode, List<ReactiveNode>> map, {Map<ReactiveNode, String>? labels,
    Map<ReactiveNode, Object?>? fns}) {
  final nodes = map.keys.toList();
  final index = <ReactiveNode, int>{for (var i = 0; i < nodes.length; i++) nodes[i]: i};
  final out = <DebugSignalGraphNode>[];
  final edges = <DebugSignalGraphEdge>[];
  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i];
    var d = _describe(node);
    final label = labels?[node];
    if (label != null || (fns?.containsKey(node) ?? false)) {
      d = DebugSignalGraphNode(
          kind: d.kind, id: d.id, epoch: d.epoch, label: d.label ?? label, value: d.value,
          hasValue: d.hasValue, debuggableFn: fns?[node] ?? d.debuggableFn, watched: d.watched);
    }
    out.add(d);
    for (final p in map[node]!) {
      edges.add(DebugSignalGraphEdge(i, index[p]!));
    }
  }
  return DebugSignalGraph(out, edges);
}

/// Returns the signal graph of a component's element injector (template
/// consumer + effects created in it) or of an environment injector
/// (its effects). Angular's `ɵgetSignalGraph`.
DebugSignalGraph getSignalGraph(Injector injector) {
  if (injector is! NodeInjector && injector is! EnvironmentInjector) {
    throw ArgumentError('getSignalGraph must be called with a NodeInjector or EnvironmentInjector');
  }
  final roots = <ReactiveNode>[];
  final labels = <ReactiveNode, String>{};
  final fns = <ReactiveNode, Object?>{};
  if (injector is NodeInjector) {
    final ref = injector.componentRef;
    final consumer = ref?.componentView.debugReactiveConsumer;
    if (consumer != null) {
      roots.add(consumer);
      if (consumer.debugName == null) {
        labels[consumer] = ref!.def.selector;
      }
      fns[consumer] = ref!.instance;
    }
  }
  roots.addAll(getFrameworkDIDebugData().resolverToEffects[injector] ?? const []);
  return _toGraph(_extract(roots), labels: labels, fns: fns);
}

/// Returns the transitive producers of the nodes with the given debug ids
/// (Angular's `ɵgetSignalTransitiveDependencies`).
DebugSignalGraph getSignalTransitiveDependencies(List<String> ids) {
  final roots = [
    for (final id in ids)
      if (debugSignalNodeById(id) case final ReactiveNode n) n,
  ];
  return _toGraph(_extract(roots));
}

/// Logs a signal's value to the console whenever it changes, or stops doing
/// so (Angular's `toggleWatchSignal`).
void toggleWatchSignal(String id, {void Function(String message)? log}) {
  final logFn = log ?? print;
  final existing = _watches[id];
  if (existing != null && !existing.destroyed) {
    existing.dispose();
    _watches.remove(id);
    return;
  }
  final target = debugSignalNodeById(id);
  if (target == null) {
    _nodesById.remove(id);
    logFn('Could not find signal with ID "$id". The ID may be wrong, or it could have been garbage collected.');
    return;
  }
  final watch = _watches[id] = _DebugWatchNode(WeakReference<ReactiveNode>(target), logFn);
  watch.run();
}

class _DebugWatchNode extends ReactiveNode {
  _DebugWatchNode(this.target, this.log) : super(consumerIsAlwaysLive: true) {
    consumerAllowSignalWrites = true;
    dirty = true;
  }

  final WeakReference<ReactiveNode> target;
  final void Function(String) log;
  bool destroyed = false;

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.effect;

  @override
  void consumerMarkedDirty() {
    if (destroyed) return;
    // Re-run after the current notification/update cycle completes.
    scheduleMicrotask(run);
  }

  void dispose() {
    if (destroyed) return;
    destroyed = true;
    consumerDestroy(this);
  }

  void run() {
    if (destroyed) return;
    final node = target.target;
    if (node == null) {
      dispose();
      return;
    }
    dirty = false;
    if (version > 0 && !consumerPollProducersForChange(this)) return;
    version++;
    final prev = consumerBeforeComputation(this);
    try {
      producerUpdateValueVersion(node);
      producerAccessed(node);
      final name = node.debugName ?? 'DevTools signal watch';
      final d = _describe(node);
      if (d.error != null) {
        log('[$name (error)]: ${d.error}');
        return;
      }
      log('[$name]: ${d.hasValue ? d.value : null}');
    } finally {
      consumerAfterComputation(this, prev);
    }
  }
}
