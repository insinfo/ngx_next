// Port of angular/packages/core/src/defer/registry.ts: the `@defer` blocks
// rendered by the server that wait for their `hydrate` triggers.
// ignore_for_file: constant_identifier_names
import 'dart:async';

import '../di/injector.dart';
import '../hydration/tokens.dart';
import 'defer.dart' show DeferBlock;

/// The [DehydratedBlockRegistry] of an application with incremental
/// hydration (Angular's `DEHYDRATED_BLOCK_REGISTRY`).
const InjectionToken<DehydratedBlockRegistry> DEHYDRATED_BLOCK_REGISTRY =
    InjectionToken<DehydratedBlockRegistry>('DEHYDRATED_BLOCK_REGISTRY');

/// The hydration of a block in progress (Angular's `PromiseWithResolvers`
/// of `DehydratedBlockRegistry.hydrating`). Completes with true once the
/// block is hydrated, false when its hydration was abandoned.
class HydratingBlock {
  final Completer<bool> _completer = Completer<bool>();

  Future<bool> get future => _completer.future;

  void resolve() {
    if (!_completer.isCompleted) _completer.complete(true);
  }

  void reject() {
    if (!_completer.isCompleted) _completer.complete(false);
  }
}

/// Port of `DehydratedBlockRegistry`.
class DehydratedBlockRegistry {
  DehydratedBlockRegistry(this.jsActionMap, this.contract, this._removeListeners);

  /// Elements with `jsaction` attributes, by block id.
  final Map<String, Set<Object>> jsActionMap;
  final EventContractDetails contract;

  /// Removes the `jsaction` attributes and stashed listeners of an element
  /// (Angular's `removeListeners`).
  final void Function(Object element) _removeListeners;

  final Map<String, DeferBlock> _registry = {};
  final Map<String, List<void Function()>> _cleanupFns = {};

  /// Blocks being hydrated.
  final Map<String, HydratingBlock> hydrating = {};

  /// Callbacks waiting for a block's `@defer` instruction.
  final Map<String, List<void Function()>> _awaitingCallbacks = {};

  void add(String blockId, DeferBlock block) {
    _registry[blockId] = block;
    // Hydration may be queued, waiting for this block (e.g. a lazily loaded
    // route): continue it.
    final callbacks = _awaitingCallbacks[blockId];
    if (callbacks != null) {
      for (final cb in List<void Function()>.of(callbacks)) {
        cb();
      }
    }
  }

  DeferBlock? get(String blockId) => _registry[blockId];

  bool has(String blockId) => _registry.containsKey(blockId);

  int get size => _registry.length;

  /// Forgets hydrated (or abandoned) blocks.
  void cleanup(List<String> hydratedBlocks) {
    removeListenersFromBlocks(hydratedBlocks);
    for (final blockId in hydratedBlocks) {
      _registry.remove(blockId);
      jsActionMap.remove(blockId);
      invokeTriggerCleanupFns(blockId);
      hydrating.remove(blockId);
      _awaitingCallbacks.remove(blockId);
    }
    if (size == 0) contract.cleanUp();
  }

  /// Port of `removeListenersFromBlocks`.
  void removeListenersFromBlocks(List<String> blockNames) {
    final elements = Set<Object>.identity();
    for (final name in blockNames) {
      final set = jsActionMap[name];
      if (set != null) elements.addAll(set);
    }
    elements.forEach(_removeListeners);
  }

  void addCleanupFn(String blockId, void Function() fn) => (_cleanupFns[blockId] ??= []).add(fn);

  void invokeTriggerCleanupFns(String blockId) {
    final fns = _cleanupFns.remove(blockId);
    if (fns == null) return;
    for (final fn in fns) {
      fn();
    }
  }

  void awaitParentBlock(String topmostParentBlock, void Function() callback) =>
      (_awaitingCallbacks[topmostParentBlock] ??= []).add(callback);
}
