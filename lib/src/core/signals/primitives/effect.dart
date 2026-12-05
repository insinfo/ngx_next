/// Port of `@angular/core/primitives/signals/src/effect.ts`.
library;

import 'graph.dart';

/// An effect can, optionally, register a cleanup function. If registered, the
/// cleanup is executed before the next effect run.
typedef EffectCleanupFn = void Function();

/// A callback passed to the effect function to register cleanup logic.
typedef EffectCleanupRegisterFn = void Function(EffectCleanupFn cleanupFn);

/// Base node for effects (Angular's `BASE_EFFECT_NODE`): always live, allows
/// signal writes and starts dirty.
abstract class BaseEffectNode extends ReactiveNode {
  BaseEffectNode() : super(consumerIsAlwaysLive: true) {
    consumerAllowSignalWrites = true;
    dirty = true;
  }

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.effect;

  /// The effect body (run inside the reactive context).
  void fn();

  /// Disconnects the effect from the graph and runs cleanups.
  void destroy();

  /// Runs registered cleanup functions.
  void cleanup();

  /// Runs the effect if any of its dependencies changed.
  void run();
}

/// Runs [node] if it has never run or if any of its producers changed.
void runEffect(BaseEffectNode node) {
  node.dirty = false;
  if (node.version > 0 && !consumerPollProducersForChange(node)) {
    return;
  }
  node.version++;
  final prevNode = consumerBeforeComputation(node);
  try {
    node.cleanup();
    node.fn();
  } finally {
    consumerAfterComputation(node, prevNode);
  }
}
