// Incremental hydration runtime: ports `triggerHydrationFromBlockName`,
// `triggerHydrationForBlockQueue` and `processAndInitTriggers`
// (angular/packages/core/src/defer/triggering.ts), the block helpers of
// hydration/utils.ts (`getParentBlockHydrationQueue`, `processBlockData`,
// `gatherDeferBlocksCommentNodes`, `appendDeferBlocksToJSActionMap`) and
// `cleanupHydratedDeferBlocks` / `cleanupLContainer` (hydration/cleanup.ts).
import 'dart:async';

import '../application_ref.dart' show ApplicationRef;
import '../debug/debug_registry.dart' show debugNodeAdapter;
import '../render/after_render.dart' show afterNextRender;
import '../defer/defer.dart' show DeferBlock;
import '../defer/registry.dart';
import '../defer/triggers.dart';
import '../di/injector.dart';
import '../transfer_state.dart';
import '../view/change_detection_scheduler.dart' show PendingTasksInternal;
import '../view/view.dart';
import 'annotate.dart' show hoverEventNames, interactionEventNames, jsactionAttribute;
import 'client.dart';
import 'dom.dart' show DomNodeType;
import 'interfaces.dart';
import 'tokens.dart';

/// The serialized `@defer` blocks with hydrate triggers, by block id.
Map<String, Object?> _deferBlockData(Injector injector) {
  final transferState = injector.get<TransferState?>(TransferState, optional: true);
  final data = transferState?.get<Object?>(makeStateKey<Object?>(nghDeferBlocksKey), null);
  return data is Map<String, Object?> ? data : const {};
}

/// The server-rendered root nodes of the dehydrated block [blockId], which
/// precede its [anchor] (debug utilities).
List<Object> dehydratedBlockRootNodes(Injector injector, String blockId, Object anchor) {
  final data = _deferBlockData(injector)[blockId];
  if (data is! Map<String, Object?>) return const [];
  final siblings = debugNodeAdapter.childNodes(debugNodeAdapter.parentNode(anchor)!);
  final end = siblings.indexWhere((n) => debugNodeAdapter.isSameNode(n, anchor));
  final start = end - _BlockSummary(data).numRootNodes;
  return siblings.sublist(start < 0 ? 0 : start, end);
}

/// Port of `getParentBlockHydrationQueue`: the blocks to hydrate, from the
/// topmost one not hydrated yet down to [deferBlockId], and the hydration
/// in progress of an ancestor to wait for, if any.
(Future<bool>?, List<String>) getParentBlockHydrationQueue(String deferBlockId, Injector injector) {
  final registry = injector.get<DehydratedBlockRegistry>(DEHYDRATED_BLOCK_REGISTRY);
  final blocks = _deferBlockData(injector);
  var isTopMostDeferBlock = false;
  String? currentBlockId = deferBlockId;
  Future<bool>? parentBlockFuture;
  final queue = <String>[];
  while (!isTopMostDeferBlock && currentBlockId != null) {
    assert(!queue.contains(currentBlockId), 'Internal error: defer block hierarchy has a cycle.');
    isTopMostDeferBlock = registry.has(currentBlockId);
    final hydratingParentBlock = registry.hydrating[currentBlockId];
    if (parentBlockFuture == null && hydratingParentBlock != null) {
      parentBlockFuture = hydratingParentBlock.future;
      break;
    }
    queue.insert(0, currentBlockId);
    final block = blocks[currentBlockId];
    currentBlockId = block is Map<String, Object?> ? block[deferParentBlockIdKey] as String? : null;
  }
  return (parentBlockFuture, queue);
}

/// Port of `triggerHydrationFromBlockName`: hydrates the block
/// [blockName] and the blocks above it that are not hydrated yet, from the
/// topmost one. [replayQueuedEventsFn] replays the events that triggered
/// the hydration (event replay).
Future<void> triggerHydrationFromBlockName(Injector injector, String blockName,
    [void Function(List<String> hydratedBlocks)? replayQueuedEventsFn]) async {
  final registry = injector.get<DehydratedBlockRegistry?>(DEHYDRATED_BLOCK_REGISTRY, optional: true);
  if (registry == null) return;
  // Each block is hydrated once.
  if (registry.hydrating.containsKey(blockName)) return;
  final (parentBlockFuture, queue) = getParentBlockHydrationQueue(blockName, injector);
  if (queue.isEmpty) return;
  // Mark the queued blocks as being hydrated before waiting, so that they
  // are not triggered again meanwhile.
  for (final blockId in queue) {
    registry.hydrating[blockId] = HydratingBlock();
  }
  if (parentBlockFuture != null && !await parentBlockFuture) {
    // The parent block was abandoned (its content differs from the server's).
    _cleanupRemainingHydrationQueue(queue, registry);
    return;
  }
  final topmostParentBlock = queue.first;
  if (registry.has(topmostParentBlock)) {
    await triggerHydrationForBlockQueue(injector, queue, replayQueuedEventsFn);
  } else {
    // The topmost block does not exist yet (a lazily loaded route, a
    // control flow branch...): continue once its `@defer` instruction ran.
    registry.awaitParentBlock(
        topmostParentBlock, () => triggerHydrationForBlockQueue(injector, queue, replayQueuedEventsFn));
  }
}

/// Port of `triggerHydrationForBlockQueue`.
Future<void> triggerHydrationForBlockQueue(Injector injector, List<String> hydrationQueue,
    [void Function(List<String> hydratedBlocks)? replayQueuedEventsFn]) async {
  final registry = injector.get<DehydratedBlockRegistry>(DEHYDRATED_BLOCK_REGISTRY);
  final pendingTasks = injector.get<PendingTasksInternal>(PendingTasksInternal);
  final taskId = pendingTasks.add();
  final lastBlockName = hydrationQueue.last;
  try {
    for (var i = 0; i < hydrationQueue.length; i++) {
      final blockId = hydrationQueue[i];
      final block = registry.get(blockId);
      if (block != null) {
        // Load the block's dependencies and render it; the nested blocks
        // run their `@defer` instruction and join the registry.
        await _triggerResourceLoadingForHydration(block);
        await _nextRender(injector);
        if (block.hasErrored) {
          // The content differs from the server's, or loading failed: drop
          // the server-rendered content of the remaining blocks.
          block.hostView.renderer.hydration?.removeDehydratedViews(block, all: true);
          _cleanupRemainingHydrationQueue(hydrationQueue.sublist(i), registry);
          break;
        }
        registry.hydrating[blockId]?.resolve();
      } else {
        // The block's `@defer` instruction did not run: the content changed
        // since the server rendered it.
        _cleanupParentContainer(i, hydrationQueue, registry);
        _cleanupRemainingHydrationQueue(hydrationQueue.sublist(i), registry);
        break;
      }
    }
    await registry.hydrating[lastBlockName]?.future;
  } finally {
    pendingTasks.remove(taskId);
  }
  replayQueuedEventsFn?.call(hydrationQueue);
  // The cleanup of the remaining server-rendered views is only safe once
  // the application is stable.
  final appRef = injector.get<ApplicationRef>(ApplicationRef);
  final lastBlock = registry.get(lastBlockName);
  if (pendingTasks.hasPendingTasks) {
    await appRef.whenStable();
    if (appRef.destroyed) return;
  }
  _cleanupHydratedDeferBlocks(lastBlock, hydrationQueue, registry, appRef);
}

Future<void> _triggerResourceLoadingForHydration(DeferBlock block) {
  final completer = Completer<void>();
  block.onComplete(completer.complete);
  block.triggerForHydration();
  return completer.future;
}

Future<void> _nextRender(Injector injector) {
  final completer = Completer<void>();
  afterNextRender(completer.complete, injector: injector);
  return completer.future;
}

void _cleanupParentContainer(int currentBlockIdx, List<String> hydrationQueue, DehydratedBlockRegistry registry) {
  // A parent block is in the queue before the current block.
  final parentBlock = currentBlockIdx > 0 ? registry.get(hydrationQueue[currentBlockIdx - 1]) : null;
  if (parentBlock != null) cleanupContainer(parentBlock);
}

void _cleanupRemainingHydrationQueue(List<String> hydrationQueue, DehydratedBlockRegistry registry) {
  for (final blockId in hydrationQueue) {
    registry.hydrating[blockId]?.reject();
  }
  registry.cleanup(hydrationQueue);
}

/// Port of `cleanupHydratedDeferBlocks`.
void _cleanupHydratedDeferBlocks(
    DeferBlock? block, List<String> hydratedBlocks, DehydratedBlockRegistry registry, ApplicationRef appRef) {
  if (block == null) return;
  registry.cleanup(hydratedBlocks);
  cleanupContainer(block);
  final hydration = appRef.renderer.hydration;
  if (hydration is ClientHydration) hydration.cleanup();
}

/// Port of `cleanupLContainer`: removes the server-rendered views no view
/// claimed in [container] and in the views it contains.
void cleanupContainer(ViewContainer container) {
  container.hostView.renderer.hydration?.removeDehydratedViews(container);
  for (final view in container.views) {
    cleanupView(view);
  }
}

/// Port of `cleanupLView`.
void cleanupView(View view) {
  for (final container in view.debugContainers) {
    cleanupContainer(container);
  }
  for (final component in view.debugComponents) {
    cleanupView(component.componentView);
  }
}

/// A `@defer` block of the server response with hydrate triggers (Angular's
/// `BlockSummary`).
class _BlockSummary {
  _BlockSummary(Map<String, Object?> data)
      : numRootNodes = (data[numRootNodesKey] as num?)?.toInt() ?? 0,
        triggers = (data[deferHydrateTriggersKey] as List<Object?>?) ?? const [];

  final int numRootNodes;
  final List<Object?> triggers;

  bool has(int trigger) => triggers.contains(trigger);

  int? get timer {
    for (final t in triggers) {
      if (t is Map<String, Object?> && t['trigger'] == DeferBlockTrigger.timer) return (t['delay'] as num?)?.toInt();
    }
    return null;
  }

  /// The `hydrate on viewport` options (an empty map without options), or
  /// null without the trigger.
  Map<String, Object?>? get viewport {
    for (final t in triggers) {
      if (t == DeferBlockTrigger.viewport) return const {};
      if (t is Map<String, Object?> && t['trigger'] == DeferBlockTrigger.viewport) {
        return (t['intersectionObserverOptions'] as Map<String, Object?>?) ?? const {};
      }
    }
    return null;
  }
}

/// Runs the incremental hydration bootstrap (Angular's
/// `_runIncrementalHydrationBootstrap`): sets up the `hydrate on idle`,
/// `immediate`, `timer` and `viewport` triggers of the server-rendered
/// blocks, and maps the elements of the blocks with `hydrate on hover` /
/// `on interaction` for event replay.
void bootstrapIncrementalHydration(Injector injector, ClientHydration hydration, Object document) {
  final dom = hydration.dom;
  final body = dom.body(document);
  if (body == null) return;
  final blocks = _deferBlockData(injector);
  final comments = <String, Object>{};
  // Port of `gatherDeferBlocksCommentNodes`.
  for (final comment in dom.comments(body)) {
    final text = dom.nodeValue(comment);
    if (text.startsWith('ngh=d')) comments[text.substring(4)] = comment;
  }
  // Port of `processAndInitTriggers`.
  final registry = injector.get<DehydratedBlockRegistry>(DEHYDRATED_BLOCK_REGISTRY);
  final triggers = injector.get<DeferTriggers?>(DeferTriggers, optional: true) ?? DeferTriggers.platform();
  final immediate = <String>[];
  blocks.forEach((blockId, data) {
    final comment = comments[blockId];
    if (comment == null || data is! Map<String, Object?>) return;
    final summary = _BlockSummary(data);
    Object? node = comment;
    for (var i = 0; i < summary.numRootNodes; i++) {
      node = dom.previousSibling(node!);
      if (node == null) break;
      if (dom.nodeType(node) != DomNodeType.element) continue;
      void hydrate() => triggerHydrationFromBlockName(injector, blockId);
      if (summary.has(DeferBlockTrigger.idle)) registry.addCleanupFn(blockId, triggers.onIdle(hydrate));
      if (summary.has(DeferBlockTrigger.immediate)) immediate.add(blockId);
      final delay = summary.timer;
      if (delay != null) registry.addCleanupFn(blockId, triggers.onTimer(delay, hydrate));
      final viewport = summary.viewport;
      if (viewport != null) {
        registry.addCleanupFn(blockId, triggers.onViewport(node, hydrate, viewport.isEmpty ? null : viewport));
      }
    }
  });
  // Started together, without waiting for each other.
  for (final blockId in immediate) {
    triggerHydrationFromBlockName(injector, blockId);
  }
  // Port of `appendDeferBlocksToJSActionMap`.
  final jsActionMap = injector.get<Map<String, Set<Object>>>(JSACTION_BLOCK_ELEMENT_MAP);
  for (final element in dom.elementsWithAttribute(body, jsactionAttribute)) {
    final actions = dom.getAttribute(element, jsactionAttribute) ?? '';
    final blockId = dom.getAttribute(element, deferBlockSsrIdAttribute);
    if (blockId == null) continue;
    final isBlockTrigger = [...hoverEventNames, ...interactionEventNames].any((e) => actions.contains('$e:;'));
    if (isBlockTrigger) (jsActionMap[blockId] ??= Set<Object>.identity()).add(element);
  }
}
