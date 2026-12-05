/// Port of `@angular/core/primitives/signals/src/graph.ts` (Angular v22).
///
/// The reactive graph: producers, consumers, the global epoch and the
/// incrementally-rebuilt linked lists of producer/consumer edges.
///
/// Angular builds nodes with object-literal prototypes
/// (`Object.create(REACTIVE_NODE)`); in Dart [ReactiveNode] is a base class
/// whose overridable members (`producerMustRecompute`, `producerRecomputeValue`,
/// `consumerMarkedDirty`, `consumerOnSignalRead`, `kind`) replace the
/// prototype slots. The algorithms (epochs, versions, dirty flags, live
/// consumer tracking) are kept identical to the TypeScript source.
library;

/// Monotonic version counter (Angular's branded `Version` number).
typedef Version = int;

/// Hook invoked with a node (`ReactiveHookFn` in Angular).
typedef ReactiveHookFn = void Function(ReactiveNode node);

/// The currently active consumer, if running code in a reactive context.
ReactiveNode? _activeConsumer;

/// Whether we are currently propagating dirty notifications.
bool _inNotificationPhase = false;

/// Global epoch counter. Incremented whenever a source signal is set.
///
/// Starts at 1 so that `0` can be used as the "no epoch" marker for
/// [ReactiveLink.knownValidAtEpoch] (Angular uses `null`).
int _epoch = 1;

/// Marker stored in [ReactiveLink.knownValidAtEpoch] meaning "cannot be assumed
/// valid based on the epoch" (Angular's `null`). Avoids a boxed `int?`.
const int noEpoch = 0;

/// If set, called after a producer [ReactiveNode] is created.
ReactiveHookFn? _postProducerCreatedFn;

/// Sets the active consumer and returns the previous one.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
ReactiveNode? setActiveConsumer(ReactiveNode? consumer) {
  final prev = _activeConsumer;
  _activeConsumer = consumer;
  return prev;
}

/// The currently active consumer, or `null` outside a reactive context.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
ReactiveNode? getActiveConsumer() => _activeConsumer;

/// Whether dirty notifications are currently being propagated.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool isInNotificationPhase() => _inNotificationPhase;

/// The current value of the global epoch (exposed for debugging/tests).
int get currentEpoch => _epoch;

/// Kind of a reactive node (used by devtools).
enum ReactiveNodeKind {
  signal,
  computed,
  effect,
  template,
  linkedSignal,
  afterRenderEffectPhase,
  childSignalProp,
  unknown,
}

/// An edge of the reactive graph. It is simultaneously an entry of the
/// consumer's `producers` list and (when the consumer is live) of the
/// producer's `consumers` list.
final class ReactiveLink {
  ReactiveLink(
    this.producer,
    this.consumer,
    this.nextProducer,
    this.knownValidAtEpoch,
    this.lastReadVersion,
  );

  final ReactiveNode producer;
  final ReactiveNode consumer;

  /// Stores the epoch that holds when this link was observed, allowing
  /// subsequent observations of the same producer to realize that there's an
  /// existing link, avoiding the creation of a new, redundant link. A value of
  /// [noEpoch] indicates that the link cannot be assumed to be valid based on
  /// the epoch counter.
  int knownValidAtEpoch;
  int lastReadVersion;
  ReactiveLink? prevConsumer;
  ReactiveLink? nextConsumer;
  ReactiveLink? nextProducer;
}

/// A producer and/or consumer which participates in the reactive graph.
///
/// Producer nodes which are accessed when a consumer node is the active
/// consumer are tracked as dependencies of that consumer.
///
/// Certain consumers are also tracked as "live" consumers and create edges in
/// the other direction, from producer to consumer. These edges are used to
/// propagate change notifications when a producer's value is updated.
///
/// A node may be both a producer and consumer.
///
/// The defaults of this class correspond to Angular's `REACTIVE_NODE`.
class ReactiveNode {
  ReactiveNode({this.consumerIsAlwaysLive = false});

  /// Version of the value that this node produces.
  ///
  /// Incremented whenever a new value is produced by this node which is not
  /// equal to the previous value.
  Version version = 0;

  /// Epoch at which this node is verified to be clean.
  Version lastCleanEpoch = 0;

  /// Whether this node (in its consumer capacity) is dirty.
  bool dirty = false;

  /// Whether this node is currently rebuilding its producer list.
  bool recomputing = false;

  /// Producers which are dependencies of this consumer.
  ReactiveLink? producers;

  /// Last link in the [producers] list. While recomputing, tracks the
  /// producers accessed so far.
  ReactiveLink? producersTail;

  /// Linked list of live consumers of this producer. Its length is effectively
  /// the reference count of this node.
  ReactiveLink? consumers;
  ReactiveLink? consumersTail;

  /// Whether writes to signals are allowed when this consumer is active.
  bool consumerAllowSignalWrites = false;

  /// Whether this consumer is live regardless of having live consumers itself
  /// (effects, watches, templates).
  final bool consumerIsAlwaysLive;

  /// A debug name for the node (Angular DevTools).
  String? debugName;

  /// Kind of node.
  ReactiveNodeKind get kind => ReactiveNodeKind.unknown;

  /// Whether this producer needs to recompute independently of the graph (e.g.
  /// no value computed yet).
  bool producerMustRecompute() => false;

  /// Recomputes this producer's value.
  void producerRecomputeValue() {}

  /// Called after this consumer was marked dirty.
  void consumerMarkedDirty() {}

  /// Called when [producer] is read while this node is the active consumer.
  void consumerOnSignalRead(ReactiveNode producer) {}
}

Never _throwReadDuringNotification() {
  throw StateError('Assertion error: signal read during notification phase');
}

/// Called by implementations when a producer's signal is read.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void producerAccessed(ReactiveNode node) {
  if (_inNotificationPhase) _throwReadDuringNotification();
  final consumer = _activeConsumer;
  // Accessed outside of a reactive context, so nothing to record.
  if (consumer == null) return;
  _producerAccessedInContext(node, consumer);
}

void _producerAccessedInContext(ReactiveNode node, ReactiveNode consumer) {
  consumer.consumerOnSignalRead(node);

  final prevProducerLink = consumer.producersTail;

  // If the last producer we accessed is the same as the current one, we can
  // skip adding a new link.
  if (prevProducerLink != null && identical(prevProducerLink.producer, node)) {
    return;
  }

  ReactiveLink? nextProducerLink;
  final isRecomputing = consumer.recomputing;
  if (isRecomputing) {
    // If we're incrementally rebuilding the producers list, check if the next
    // producer in the list is the same as the one we're trying to add.
    nextProducerLink = prevProducerLink != null
        ? prevProducerLink.nextProducer
        : consumer.producers;
    if (nextProducerLink != null &&
        identical(nextProducerLink.producer, node)) {
      consumer.producersTail = nextProducerLink;
      nextProducerLink.lastReadVersion = node.version;
      nextProducerLink.knownValidAtEpoch = _epoch;
      return;
    }
  }

  final prevConsumerLink = node.consumersTail;

  // If the producer we're accessing already has a link to this consumer, we
  // can skip adding a new link.
  if (prevConsumerLink != null &&
      identical(prevConsumerLink.consumer, consumer) &&
      (!isRecomputing || prevConsumerLink.knownValidAtEpoch == _epoch)) {
    return;
  }

  // We need to create a new link between the producer and the consumer.
  final isLive = _consumerIsLive(consumer);
  // Instead of eagerly destroying the previous link, we delay until we've
  // finished recomputing the producers list. `prevConsumer` is only set when
  // the link is actually inserted in the producer's consumer list.
  final newLink =
      ReactiveLink(node, consumer, nextProducerLink, _epoch, node.version);
  consumer.producersTail = newLink;
  if (prevProducerLink != null) {
    prevProducerLink.nextProducer = newLink;
  } else {
    consumer.producers = newLink;
  }

  if (isLive) {
    _producerAddLiveConsumer(node, newLink);
  }
}

/// Increment the global epoch counter.
///
/// Called by source producers (not computeds) whenever their values change.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void producerIncrementEpoch() {
  _epoch++;
}

/// Ensure this producer's `version` is up-to-date.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void producerUpdateValueVersion(ReactiveNode node) {
  if (!node.dirty) {
    // A clean live consumer will be marked dirty by producers, so its version
    // is guaranteed to be up-to-date.
    if (node.consumerIsAlwaysLive || node.consumers != null) return;
    // Non-live consumers can skip polling if they were found clean at the
    // current epoch.
    if (node.lastCleanEpoch == _epoch) return;
  }
  _producerUpdateValueVersionSlow(node);
}

void _producerUpdateValueVersionSlow(ReactiveNode node) {
  if (!node.producerMustRecompute() && !consumerPollProducersForChange(node)) {
    // None of our producers report a change since the last time they were
    // read, so no recomputation is necessary.
    producerMarkClean(node);
    return;
  }

  node.producerRecomputeValue();

  // After recomputing the value, we're no longer dirty.
  producerMarkClean(node);
}

/// Propagate a dirty notification to live consumers of this producer.
void producerNotifyConsumers(ReactiveNode node) {
  if (node.consumers == null) return;

  // Prevent signal reads when we're updating the graph.
  final prev = _inNotificationPhase;
  _inNotificationPhase = true;
  try {
    for (var link = node.consumers; link != null; link = link.nextConsumer) {
      final consumer = link.consumer;
      if (!consumer.dirty) {
        consumerMarkDirty(consumer);
      }
    }
  } finally {
    _inNotificationPhase = prev;
  }
}

/// Whether producers are currently allowed to initiate updates, based on the
/// current consumer context.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool producerUpdatesAllowed() {
  final consumer = _activeConsumer;
  return consumer == null || consumer.consumerAllowSignalWrites;
}

/// Marks [node] dirty, notifies its live consumers and invokes its
/// `consumerMarkedDirty` hook.
void consumerMarkDirty(ReactiveNode node) {
  node.dirty = true;
  producerNotifyConsumers(node);
  node.consumerMarkedDirty();
}

/// Marks [node] clean at the current epoch.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void producerMarkClean(ReactiveNode node) {
  node.dirty = false;
  node.lastCleanEpoch = _epoch;
}

/// Prepare this consumer to run a computation in its reactive context and set
/// it as the active consumer. Returns the previous active consumer.
ReactiveNode? consumerBeforeComputation(ReactiveNode? node) {
  if (node != null) resetConsumerBeforeComputation(node);
  return setActiveConsumer(node);
}

/// Prepare this consumer to run a computation in its reactive context.
void resetConsumerBeforeComputation(ReactiveNode node) {
  // Clear link validity state before running a computation, such that links
  // captured in a prior computation (possibly in the same epoch) are not
  // mistakenly considered valid. Only necessary if any link has
  // `knownValidAtEpoch == epoch`; the last accessed producer is used as proxy.
  if (node.producersTail?.knownValidAtEpoch == _epoch) {
    var producer = node.producers;
    while (producer != null) {
      producer.knownValidAtEpoch = noEpoch;
      producer = producer.nextProducer;
    }
  }

  node.producersTail = null;
  node.recomputing = true;
}

/// Finalize this consumer's state and restore [prevConsumer] as the active
/// consumer after a reactive computation has run.
void consumerAfterComputation(ReactiveNode? node, ReactiveNode? prevConsumer) {
  setActiveConsumer(prevConsumer);
  if (node != null) finalizeConsumerAfterComputation(node);
}

/// Finalize this consumer's state after a reactive computation has run:
/// producers that were not accessed during this run are unlinked.
void finalizeConsumerAfterComputation(ReactiveNode node) {
  node.recomputing = false;

  // Producers after `producersTail` are stale and should be removed.
  final producersTail = node.producersTail;
  var toRemove =
      producersTail != null ? producersTail.nextProducer : node.producers;
  if (toRemove != null) {
    if (_consumerIsLive(node)) {
      // Unlink each stale link from its producer's consumers list.
      do {
        toRemove = _producerRemoveLiveConsumerLink(toRemove!);
      } while (toRemove != null);
    }

    // Truncate the producers list to remove all stale links.
    if (producersTail != null) {
      producersTail.nextProducer = null;
    } else {
      node.producers = null;
    }
  }
}

/// Determine whether this consumer has any dependencies which have changed
/// since the last time they were read.
bool consumerPollProducersForChange(ReactiveNode node) {
  for (var link = node.producers; link != null; link = link.nextProducer) {
    final producer = link.producer;
    final seenVersion = link.lastReadVersion;

    // A version mismatch means the producer's value is known to have changed.
    if (seenVersion != producer.version) return true;

    // The producer might itself be stale. Force it to recompute its version.
    producerUpdateValueVersion(producer);

    // `producer.version` is now guaranteed to be up to date.
    if (seenVersion != producer.version) return true;
  }
  return false;
}

/// Disconnect this consumer from the graph.
void consumerDestroy(ReactiveNode node) {
  if (_consumerIsLive(node)) {
    // Drop all connections from the graph to this node.
    var link = node.producers;
    while (link != null) {
      link = _producerRemoveLiveConsumerLink(link);
    }
  }

  // Truncate all the linked lists to drop all connections from this node.
  node.producers = null;
  node.producersTail = null;
  node.consumers = null;
  node.consumersTail = null;
}

/// Add the consumer of [link] as a live consumer of [node].
///
/// Potentially transitive: if [node] becomes live, it becomes a live consumer
/// of all of its current producers.
void _producerAddLiveConsumer(ReactiveNode node, ReactiveLink link) {
  final consumersTail = node.consumersTail;
  final wasLive = _consumerIsLive(node);
  if (consumersTail != null) {
    link.nextConsumer = consumersTail.nextConsumer;
    consumersTail.nextConsumer = link;
  } else {
    link.nextConsumer = null;
    node.consumers = link;
  }
  link.prevConsumer = consumersTail;
  node.consumersTail = link;
  if (!wasLive) {
    for (var l = node.producers; l != null; l = l.nextProducer) {
      _producerAddLiveConsumer(l.producer, l);
    }
  }
}

ReactiveLink? _producerRemoveLiveConsumerLink(ReactiveLink link) {
  final producer = link.producer;
  final nextProducer = link.nextProducer;
  final nextConsumer = link.nextConsumer;
  final prevConsumer = link.prevConsumer;
  link.nextConsumer = null;
  link.prevConsumer = null;
  if (nextConsumer != null) {
    nextConsumer.prevConsumer = prevConsumer;
  } else {
    producer.consumersTail = prevConsumer;
  }
  if (prevConsumer != null) {
    prevConsumer.nextConsumer = nextConsumer;
  } else {
    producer.consumers = nextConsumer;
    if (!_consumerIsLive(producer)) {
      var producerLink = producer.producers;
      while (producerLink != null) {
        producerLink = _producerRemoveLiveConsumerLink(producerLink);
      }
    }
  }
  return nextProducer;
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool _consumerIsLive(ReactiveNode node) =>
    node.consumerIsAlwaysLive || node.consumers != null;

/// Whether [node] is a live consumer (always-live, or has live consumers).
bool consumerIsLive(ReactiveNode node) => _consumerIsLive(node);

/// Invokes the post-producer-created hook, if any.
void runPostProducerCreatedFn(ReactiveNode node) {
  final fn = _postProducerCreatedFn;
  if (fn != null) fn(node);
}

/// Sets the post-producer-created hook and returns the previous one.
ReactiveHookFn? setPostProducerCreatedFn(ReactiveHookFn? fn) {
  final prev = _postProducerCreatedFn;
  _postProducerCreatedFn = fn;
  return prev;
}
