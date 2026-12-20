// Port of angular/packages/core/src/render3/util/{control_flow,
// control_flow_types}.ts.
import '../defer/defer.dart' show DeferBlock, DeferBlockState;
import '../defer/registry.dart';
import '../hydration/incremental.dart' show dehydratedBlockRootNodes;
import '../hydration/interfaces.dart' show DeferBlockTrigger;
import '../view/control_flow.dart' show RepeaterContainer;
import '../view/view.dart';
import 'debug_node.dart';
import 'debug_registry.dart';

/// Information about a control flow block of a template (Angular's
/// `ControlFlowBlock`).
sealed class ControlFlowBlock {
  const ControlFlowBlock({required this.hostNode, required this.rootNodes});

  /// The comment node next to which the root nodes are rendered.
  final Object hostNode;

  /// The root nodes currently rendered by the block.
  final List<Object> rootNodes;
}

/// Information about a `@defer` block.
final class DeferBlockData extends ControlFlowBlock {
  const DeferBlockData({
    required super.hostNode,
    required super.rootNodes,
    required this.state,
    required this.incrementalHydrationState,
    required this.hasErrorBlock,
    required this.loadingBlock,
    required this.placeholderBlock,
    required this.triggers,
  });

  /// `placeholder`, `loading`, `complete`, `error` or `initial`.
  final String state;

  /// `not-configured`, `hydrated` or `dehydrated`.
  final String incrementalHydrationState;

  /// Whether the block has an `@error` block.
  final bool hasErrorBlock;

  /// The `@loading` block and its times, in milliseconds.
  final ({bool exists, int? minimumTime, int? afterTime}) loadingBlock;

  /// The `@placeholder` block and its time, in milliseconds.
  final ({bool exists, int? minimumTime}) placeholderBlock;

  /// The triggers of the block, as text.
  final List<String> triggers;
}

/// Information about a `@for` block.
final class ForLoopBlockData extends ControlFlowBlock {
  const ForLoopBlockData({
    required super.hostNode,
    required super.rootNodes,
    required this.items,
    required this.hasEmptyBlock,
    required this.trackExpression,
  });

  /// The rendered items.
  final List<Object?> items;

  /// Whether the block has an `@empty` block.
  final bool hasEmptyBlock;

  /// `$index`, `item`, or `function` for other expressions.
  final String trackExpression;
}

/// The `@defer` and `@for` blocks rendered inside [node], in the order of the
/// templates.
List<ControlFlowBlock> getControlFlowBlocks(Object node) {
  // The host element of a root component has no declaring view.
  final view = debugOwningViewOfNode(node) ?? debugContextOf(node)?.component?.componentView;
  final results = <ControlFlowBlock>[];
  if (view != null) _findControlFlowBlocks(debugNodeAdapter, node, view, results);
  return results;
}

void _findControlFlowBlocks(DebugNodeAdapter adapter, Object node, View view, List<ControlFlowBlock> results) {
  for (final child in view.debugChildren) {
    if (child is ComponentRef<Object?>) {
      _findControlFlowBlocks(adapter, node, child.componentView, results);
      continue;
    }
    final container = child as ViewContainer;
    // The view may be larger than [node].
    if ((container is DeferBlock || container is RepeaterContainer) && _contains(adapter, node, container.anchor)) {
      results.add(container is DeferBlock ? _deferBlockData(container) : _forLoopBlockData(container as RepeaterContainer));
    }
    for (final embedded in container.views) {
      _findControlFlowBlocks(adapter, node, embedded, results);
    }
  }
}

bool _contains(DebugNodeAdapter adapter, Object ancestor, Object node) {
  Object? current = node;
  while (current != null) {
    if (adapter.isSameNode(current, ancestor)) return true;
    current = adapter.parentNode(current);
  }
  return false;
}

List<Object> _rootNodesOf(ViewContainer container) => [
      for (final view in container.views)
        for (final root in view.rootNodes) ...collectNativeNodes(viewRootItem(view, root)),
    ];

DeferBlockData _deferBlockData(DeferBlock block) {
  final details = block.details;
  final id = block.ssrUniqueId;
  final hydrateTriggers = details.hydrateTriggers;
  var hydration = 'not-configured';
  if (id != null && hydrateTriggers != null && !hydrateTriggers.containsKey(DeferBlockTrigger.never)) {
    final registry = block.hostView.injector.get<DehydratedBlockRegistry?>(DEHYDRATED_BLOCK_REGISTRY, optional: true);
    if (registry != null) hydration = registry.has(id) ? 'dehydrated' : 'hydrated';
  }
  final state = block.debugState;
  return DeferBlockData(
    hostNode: block.anchor,
    rootNodes: block.views.isEmpty && hydration == 'dehydrated'
        ? dehydratedBlockRootNodes(block.hostView.injector, id!, block.anchor)
        : _rootNodesOf(block),
    state: state < 0 ? 'initial' : DeferBlockState.values[state].name,
    incrementalHydrationState: hydration,
    hasErrorBlock: details.hasError,
    loadingBlock: (
      exists: details.hasLoading,
      minimumTime: details.loadingMinimumTime,
      afterTime: details.loadingAfterTime,
    ),
    placeholderBlock: (exists: details.hasPlaceholder, minimumTime: details.placeholderMinimumTime),
    triggers: [...?details.debugTriggers]..sort(),
  );
}

ForLoopBlockData _forLoopBlockData(RepeaterContainer<Object?> block) => ForLoopBlockData(
      hostNode: block.anchor,
      rootNodes: _rootNodesOf(block),
      items: block.debugItems,
      hasEmptyBlock: block.emptyContainer != null,
      trackExpression: block.debugTrackExpression,
    );
