// Port of angular/devtools/projects/protocol/src/lib/message-bus.ts and
// priority-aware-message-bus.ts, plus the `Events` topic names.
import 'dart:async';

/// Topic names of Angular DevTools' `Events` interface. Arguments travel as
/// a JSON-compatible positional list.
abstract final class Topic {
  static const handshake = 'handshake';
  static const shutdown = 'shutdown';
  static const queryNgAvailability = 'queryNgAvailability';
  static const ngAvailability = 'ngAvailability';
  static const inspectorStart = 'inspectorStart';
  static const inspectorEnd = 'inspectorEnd';
  static const getSignalGraph = 'getSignalGraph';
  static const latestSignalGraph = 'latestSignalGraph';
  static const getSignalTransitiveDependencies = 'getSignalTransitiveDependencies';
  static const signalTransitiveDependencies = 'signalTransitiveDependencies';
  static const getSignalNestedProperties = 'getSignalNestedProperties';
  static const signalNestedProperties = 'signalNestedProperties';
  static const getNestedProperties = 'getNestedProperties';
  static const nestedProperties = 'nestedProperties';
  static const setSelectedComponent = 'setSelectedComponent';
  static const getRoutes = 'getRoutes';
  static const updateRouterTree = 'updateRouterTree';
  static const navigateRoute = 'navigateRoute';
  static const componentTreeDirty = 'componentTreeDirty';
  static const getLatestComponentExplorerView = 'getLatestComponentExplorerView';
  static const latestComponentExplorerView = 'latestComponentExplorerView';
  static const updateState = 'updateState';
  static const logValue = 'logValue';
  static const startProfiling = 'startProfiling';
  static const stopProfiling = 'stopProfiling';
  static const sendProfilerChunk = 'sendProfilerChunk';
  static const profilerResults = 'profilerResults';
  static const createHighlightOverlay = 'createHighlightOverlay';
  static const removeHighlightOverlay = 'removeHighlightOverlay';
  static const highlightComponent = 'highlightComponent';
  static const selectComponent = 'selectComponent';
  static const removeComponentHighlight = 'removeComponentHighlight';
  static const getInjectorProviders = 'getInjectorProviders';
  static const latestInjectorProviders = 'latestInjectorProviders';
  static const logProvider = 'logProvider';
  static const getTransferState = 'getTransferState';
  static const transferStateData = 'transferStateData';
  static const latestCdData = 'latestCdData';
  static const contentScriptConnected = 'contentScriptConnected';
  static const contentScriptDisconnected = 'contentScriptDisconnected';
  static const enableFrameConnection = 'enableFrameConnection';
  static const frameConnected = 'frameConnected';
  static const detectAngular = 'detectAngular';
  static const backendInstalled = 'backendInstalled';
  static const backendReady = 'backendReady';
  static const setConfig = 'setConfig';
  static const devtoolsShutdown = 'devtoolsShutdown';
  static const log = 'log';
  static const toggleWatchSignal = 'toggleWatchSignal';
}

/// Callback receiving a topic's positional arguments.
typedef TopicCallback = void Function(List<Object?> args);

/// Callback receiving any topic.
typedef AnyTopicCallback = void Function(String topic, List<Object?> args);

/// Angular's `MessageBus<Events>`.
abstract class MessageBus {
  /// Subscribes to [topic]; returns the unsubscribe function.
  void Function() on(String topic, TopicCallback cb);

  void once(String topic, TopicCallback cb);

  /// Emits [topic]; returns false if the bus dropped the message.
  bool emit(String topic, [List<Object?>? args]);

  void destroy();
}

/// Normalizes the `args` field of a wire message.
List<Object?> messageArgs(Object? args) => args is List ? List<Object?>.of(args) : const [];

/// A bus delivering to a peer in the same isolate (tests, embedded UIs).
class InMemoryMessageBus extends MessageBus {
  InMemoryMessageBus._();

  /// Two connected ends: what one emits, the other receives (on a
  /// microtask, like `postMessage`; synchronous when [sync]).
  static (InMemoryMessageBus, InMemoryMessageBus) pair({bool sync = false}) {
    final a = InMemoryMessageBus._().._sync = sync;
    final b = InMemoryMessageBus._().._sync = sync;
    a._peer = b;
    b._peer = a;
    return (a, b);
  }

  late InMemoryMessageBus _peer;
  bool _sync = false;
  bool _destroyed = false;
  final List<(String?, AnyTopicCallback)> _listeners = [];

  /// Every message emitted by this end, in order (for tests).
  final List<(String, List<Object?>)> sent = [];

  void Function() onAny(AnyTopicCallback cb) {
    final entry = (null, cb);
    _listeners.add(entry);
    return () => _listeners.remove(entry);
  }

  @override
  void Function() on(String topic, TopicCallback cb) {
    final entry = (topic, (String _, List<Object?> args) => cb(args));
    _listeners.add(entry);
    return () => _listeners.remove(entry);
  }

  @override
  void once(String topic, TopicCallback cb) {
    late void Function() off;
    off = on(topic, (args) {
      off();
      cb(args);
    });
  }

  @override
  bool emit(String topic, [List<Object?>? args]) {
    if (_destroyed) return false;
    final list = args ?? const [];
    sent.add((topic, list));
    if (_sync) {
      _peer._deliver(topic, list);
    } else {
      scheduleMicrotask(() => _peer._deliver(topic, list));
    }
    return true;
  }

  void _deliver(String topic, List<Object?> args) {
    if (_destroyed) return;
    for (final (t, cb) in List.of(_listeners)) {
      if (t == null || t == topic) cb(topic, args);
    }
  }

  @override
  void destroy() {
    _destroyed = true;
    _listeners.clear();
  }
}

/// Port of `PriorityAwareMessageBus`: throttles component-tree requests and
/// drops them while a nested-properties request is in flight.
class PriorityAwareMessageBus extends MessageBus {
  PriorityAwareMessageBus(this._bus, {Timer Function(Duration, void Function())? setTimeout})
      : _setTimeout = setTimeout ?? Timer.new;

  final MessageBus _bus;
  final Timer Function(Duration, void Function()) _setTimeout;
  final Set<String> _throttled = {};
  final Set<String> _inProgress = {};

  static const Map<String, int> _throttleMethods = {Topic.getLatestComponentExplorerView: 100};
  static const Map<String, List<String>> _topicBlockSequence = {
    Topic.getLatestComponentExplorerView: [Topic.getNestedProperties],
  };
  static const Map<String, String> _topicResponse = {Topic.getNestedProperties: Topic.nestedProperties};
  static const Map<String, String> _topicRequest = {Topic.nestedProperties: Topic.getNestedProperties};

  @override
  void Function() on(String topic, TopicCallback cb) => _bus.on(topic, (args) {
        cb(args);
        _afterMessage(topic);
      });

  @override
  void once(String topic, TopicCallback cb) => _bus.once(topic, (args) {
        cb(args);
        _afterMessage(topic);
      });

  @override
  bool emit(String topic, [List<Object?>? args]) {
    if (_throttled.contains(topic)) return false;
    if (_topicResponse.containsKey(topic)) _inProgress.add(topic);
    final blockedBy = _topicBlockSequence[topic];
    if (blockedBy != null) {
      for (final blocker in blockedBy) {
        if (_inProgress.contains(blocker)) return false;
      }
    }
    final throttle = _throttleMethods[topic];
    if (throttle != null) {
      _throttled.add(topic);
      _setTimeout(Duration(milliseconds: throttle), () => _throttled.remove(topic));
    }
    return _bus.emit(topic, args);
  }

  @override
  void destroy() => _bus.destroy();

  void _afterMessage(String topic) {
    final request = _topicRequest[topic];
    if (request != null) _inProgress.remove(request);
  }
}

/// Port of shell-browser/src/app/comm-utils.ts.
String stripUrlQueryParamsAndFragment(String url) {
  final q = url.indexOf('?');
  if (q > -1) url = url.substring(0, q);
  final h = url.indexOf('#');
  if (h > -1) url = url.substring(0, h);
  return url;
}

String contentScriptUri(String href) => 'angular-devtools-content-script-${stripUrlQueryParamsAndFragment(href)}';

String backendUri(String href) => 'angular-devtools-backend-${stripUrlQueryParamsAndFragment(href)}';

String detectAngularScriptUri(String href) =>
    'angular-devtools-detect-angular-${stripUrlQueryParamsAndFragment(href)}';
