// Port of ng-devtools-backend/src/lib/client-event-subscribers.ts: answers
// the DevTools UI over a [MessageBus].
import 'dart:async';

import '../../core/debug/chrome_dev_tools_performance.dart' show getComponentInstanceDeepLinkId;
import '../../core/debug/debug.dart' as debug;
import '../../core/di/injector.dart';
import '../../router/router_library.dart' as r show Router;
import '../protocol/message_bus.dart';
import '../protocol/messages.dart' as p;
import 'config.dart';
import 'directive_forest.dart';
import 'directive_state.dart';
import 'host.dart';
import 'injector_tree.dart';
import 'object_access.dart';
import 'profiler.dart';
import 'router_tree.dart';
import 'state_serializer.dart';

/// Version reported in `ngAvailability`.
// TODO(ngx): keep in sync with pubspec.yaml (no build step generates it).
const String ngxDevToolsVersion = '0.1.0-dev.1';

/// The in-page DevTools backend: one per inspected page.
class DevToolsBackend {
  DevToolsBackend(this.bus, {DevToolsHost host = const HeadlessDevToolsHost(), Duration treeDirtyDebounce = const Duration(milliseconds: 250)})
      : _host = host,
        _treeDirtyDebounce = treeDirtyDebounce {
    manager = DirectiveForestManager(isCustomElement: host.isCustomElement);
    profiler = NgxDevToolsProfiler(manager.tracker);
    capture = ProfilerCapture(manager, profiler, isCustomElement: host.isCustomElement);
    manager.onIndexForest((output) {
      injectors.nodeInjectorToResolutionPath.clear();
      profiler.onIndexForest(output.newNodes, output.removedNodes);
    });
    _subscribe();
  }

  final MessageBus bus;
  final DevToolsHost _host;
  final Duration _treeDirtyDebounce;
  late final DirectiveForestManager manager;
  late final NgxDevToolsProfiler profiler;
  late final ProfilerCapture capture;
  final InjectorRegistry injectors = InjectorRegistry();
  final DevtoolsConfigState config = getConfig();
  final List<void Function()> _cleanups = [];
  Timer? _treeDirtyTimer;
  p.ElementPosition? _lastSignalGraphElement;
  final Map<Object, debug.DebugSignalGraph> _componentSignalGraphs = Map.identity();
  bool _initialized = false;

  void _on(String topic, TopicCallback cb) {
    _cleanups.add(bus.on(topic, (args) {
      try {
        cb(args);
      } on Object catch (e, st) {
        _host.log('error', 'DevTools backend failed handling `$topic`: $e', [st]);
      }
    }));
  }

  static Object? _arg(List<Object?> args, int i) => i < args.length ? args[i] : null;

  static p.Json _json(Object? v) => (v as Map).cast<String, Object?>();

  static List<int> _position(Object? v) => [for (final e in v as List) (e as num).toInt()];

  void _subscribe() {
    // TODO(ngx): the change-detection data stream (`latestCdData`), the
    // change-detection highlighter, the hydration overlays and the Chrome
    // performance-panel track (config keys cdDataStream, cdHighlighting,
    // hydrationOverlays, performanceTrack) are not ported yet.
    _on(Topic.shutdown, (_) => shutdown());
    _on(Topic.devtoolsShutdown, (_) {
      _host.stopInspecting();
      _host.removeAllHighlights();
    });
    _on(Topic.getLatestComponentExplorerView, (args) {
      final q = _arg(args, 0);
      getLatestComponentExplorerView(q == null ? null : p.ComponentExplorerViewQuery.fromJson(_json(q)));
    });
    _on(Topic.queryNgAvailability, (_) => checkForAngular());
    _on(Topic.startProfiling, (_) => capture.start((frame) => bus.emit(Topic.sendProfilerChunk, [frame.toJson()])));
    _on(Topic.stopProfiling, (_) => bus.emit(Topic.profilerResults, [capture.stop().toJson()]));
    _on(Topic.setSelectedComponent, (args) {
      final position = _position(_arg(args, 0));
      _host.setConsoleReference(queryDirectiveForest(position, manager.getIndexedDirectiveForest()), position);
    });
    _on(Topic.getNestedProperties, (args) {
      getNestedProperties(p.DirectivePosition.fromJson(_json(args[0])), (args[1] as List).cast<String>());
    });
    _on(Topic.getRoutes, (_) => getRoutes());
    _on(Topic.navigateRoute, (args) {
      final router = _router();
      if (router != null) {
        navigateByUrl(router, args[0] as String);
      } else {
        _host.log('warn', 'Router not found or navigateByUrl method not available');
      }
    });
    _on(Topic.getSignalNestedProperties, (args) {
      getSignalNestedProperties(p.SignalNodePosition.fromJson(_json(args[0])), (args[1] as List).cast<String>());
    });
    _on(Topic.updateState, (args) {
      updateDirectiveState(p.UpdatedStateData.fromJson(_json(args[0])), buildDirectiveForest(isCustomElement: _host.isCustomElement),
          warn: (m) => _host.log('warn', m));
    });
    _on(Topic.logValue, (args) {
      final info = _json(args[0]);
      final value = directiveValue(
        p.DirectivePosition.fromJson(_json(info['directiveId'])),
        (info['keyPath'] as List?)?.cast<String>(),
        buildDirectiveForest(isCustomElement: _host.isCustomElement),
      );
      _host.consoleLog(value);
    });
    _on(Topic.getInjectorProviders, (args) => getInjectorProviders(p.SerializedInjector.fromJson(_json(args[0]))));
    _on(Topic.logProvider, (args) {
      logProvider(p.SerializedInjector.fromJson(_json(args[0])), p.SerializedProviderRecord.fromJson(_json(args[1])));
    });
    _on(Topic.getTransferState, (_) => getTransferState());
    _on(Topic.setConfig, (args) => config.set(_json(args[0])));
    _on(Topic.log, (args) {
      final e = _json(args[0]);
      final level = e['level'];
      if (const {'log', 'info', 'warn', 'debug', 'error'}.contains(level)) {
        _host.log(level as String, e['message']);
      } else {
        _host.log('warn', 'Invalid log level attempted: $level');
      }
    });
    _on(Topic.getSignalGraph, (args) => getSignalGraph(_position(args[0])));
    _on(Topic.toggleWatchSignal, (args) {
      debug.toggleWatchSignal(args[0] as String, log: (m) => _host.log('log', m));
      final last = _lastSignalGraphElement;
      if (last != null) getSignalGraph(last);
    });
    _on(Topic.getSignalTransitiveDependencies, (args) {
      final ids = [for (final n in args[0] as List) _json(n)['id'] as String];
      final graph = debug.getSignalTransitiveDependencies(ids);
      bus.emit(Topic.signalTransitiveDependencies, [_serializeGraph(graph).toJson()]);
    });

    // Angular checks appIsAngularInDevMode/Ivy/supported version: the ngx
    // backend only exists in dev-mode builds.
    _setupInspector();
    final sub = profiler.changeDetection.listen((_) {
      _treeDirtyTimer?.cancel();
      _treeDirtyTimer = Timer(_treeDirtyDebounce, () => bus.emit(Topic.componentTreeDirty));
    });
    _cleanups.add(sub.cancel);
    _cleanups.add(config.onChange(p.DevtoolsConfigKeys.deferBlocks, (_) => bus.emit(Topic.componentTreeDirty)));
    _cleanups.add(config.onChange(p.DevtoolsConfigKeys.forBlocks, (_) => bus.emit(Topic.componentTreeDirty)));
  }

  void _setupInspector() {
    final options = ComponentInspectorOptions(
      onComponentEnter: (id) => bus.emit(Topic.highlightComponent, [id]),
      onComponentLeave: () => bus.emit(Topic.removeComponentHighlight),
      onComponentSelect: (id) => bus.emit(Topic.selectComponent, [id]),
    );
    _on(Topic.inspectorStart, (_) => _host.startInspecting(options));
    _on(Topic.inspectorEnd, (_) => _host.stopInspecting());
    _on(Topic.createHighlightOverlay, (args) {
      final el = findNodeInForest(_position(args[0]), manager.getDirectiveForest());
      if (el == null) return;
      final dir = debug.getComponent(el) ?? debug.getDirectives(el).firstOrNull;
      _host.highlight(el, dir == null ? '' : debug.debugClassNameOf(dir));
    });
    _on(Topic.removeHighlightOverlay, (_) => _host.removeAllHighlights());
  }

  /// Supported APIs (Angular's `getSupportedApis`): ngx implements the
  /// whole debug API surface in dev mode.
  static const p.SupportedApis supportedApis = p.SupportedApis(
    profiler: true,
    dependencyInjection: true,
    routes: true,
    signals: true,
    transferState: true,
    signalPropertiesInspection: true,
    signalWatch: true,
    transitiveSignalDepsInspection: true,
  );

  /// `queryNgAvailability` handler.
  void checkForAngular() {
    if (!_initialized) {
      _initialized = true;
      manager.indexForest();
    }
    bus.emit(Topic.ngAvailability, [
      const p.NgAvailability(version: ngxDevToolsVersion, devMode: true, ivy: true, hydration: false, supportedApis: supportedApis)
          .toJson()
    ]);
  }

  /// `getLatestComponentExplorerView` handler.
  void getLatestComponentExplorerView(p.ComponentExplorerViewQuery? query) {
    manager.indexForest();
    final forest = _prepareForestForSerialization(manager.getIndexedDirectiveForest(), includeResolutionPath: true);
    if (query == null) {
      bus.emit(Topic.latestComponentExplorerView, [p.ComponentExplorerView(forest).toJson()]);
      return;
    }
    final state = getLatestDirectiveState(query, manager.getDirectiveForest(), injectors,
        dependencyInjectionSupported: supportedApis.dependencyInjection);
    bus.emit(Topic.latestComponentExplorerView, [p.ComponentExplorerView(forest, state).toJson()]);
  }

  List<p.DevToolsNode> _prepareForestForSerialization(List<ComponentTreeNode> roots, {bool includeResolutionPath = false}) {
    return [
      for (final node in roots)
        p.DevToolsNode(
          tagName: node.tagName,
          component: node.component == null
              ? null
              : p.ComponentType(
                  name: node.component!.name,
                  isElement: node.component!.isElement,
                  id: manager.getDirectiveId(node.component!.instance)!,
                  instanceId: getComponentInstanceDeepLinkId(node.component!.instance),
                ),
          directives: node.directives
              ?.map((d) => p.DirectiveType(name: d.name, id: manager.getDirectiveId(d.instance)!))
              .toList(),
          children: _prepareForestForSerialization(node.children, includeResolutionPath: includeResolutionPath),
          hydration: node.hydration,
          controlFlowBlock: node.controlFlowBlock,
          isStatic: node.isStatic,
          changeDetection: node.component == null ? null : directiveCdStrategy(node.component!.instance),
          hasNativeElement: node.nativeElement != null,
          resolutionPath: includeResolutionPath ? getNodeDIResolutionPath(injectors, node.nativeElement) : null,
        )
    ];
  }

  /// `getNestedProperties` handler.
  void getNestedProperties(p.DirectivePosition position, List<String> propPath) {
    void emitEmpty() => bus.emit(Topic.nestedProperties, [position.toJson(), p.Properties(props: {}).toJson(), propPath]);
    final node = queryDirectiveForest(position.element, manager.getIndexedDirectiveForest());
    if (node == null) return emitEmpty();
    final DirectiveInstanceType? current =
        position.directive == null ? node.component : node.directives?.elementAtOrNull(position.directive!);
    if (current == null) return emitEmpty();
    Object? data = current.instance;
    for (final prop in propPath) {
      try {
        data = unwrapSignal(DebugObjectAccess.read(unwrapSignal(data), prop));
      } on Object {
        data = null;
      }
      if (data == null) _host.log('error', 'Cannot access the properties $propPath of ${node.tagName}');
    }
    bus.emit(Topic.nestedProperties, [position.toJson(), p.Properties(props: serializeDirectiveState(data)).toJson(), propPath]);
  }

  /// `getSignalNestedProperties` handler.
  void getSignalNestedProperties(p.SignalNodePosition position, List<String> propPath) {
    void emitEmpty() => bus.emit(Topic.signalNestedProperties, [p.Properties(props: {}).toJson(), propPath]);
    final locator = position.locator;
    debug.DebugSignalGraph? graph;
    if (locator is List<int>) {
      final node = queryDirectiveForest(locator, manager.getIndexedDirectiveForest());
      final el = node?.nativeElement;
      if (el == null) return emitEmpty();
      final injector = getInjectorFromElementNode(el);
      if (injector == null) return emitEmpty();
      graph = _componentSignalGraphs[el] ??= debug.getSignalGraph(injector);
    } else if (locator is p.DebugSignalGraphNode) {
      graph = debug.getSignalTransitiveDependencies([locator.id]);
    } else {
      throw ArgumentError('Unsupported `getSignalNestedProperties` locator argument.');
    }
    final current = graph.nodes.where((n) => n.id == position.signalId).firstOrNull;
    if (current == null) return emitEmpty();
    Object? data = current.value;
    for (final prop in propPath) {
      try {
        data = DebugObjectAccess.read(unwrapSignal(data), prop);
      } on Object {
        data = null;
      }
      if (data == null) _host.log('error', 'Cannot access the properties $propPath of ${position.signalId}');
    }
    bus.emit(Topic.signalNestedProperties, [p.Properties(props: serializeDirectiveState(data)).toJson(), propPath]);
  }

  Injector? _rootInjector() {
    final forest = manager.getIndexedDirectiveForest();
    final root = forest.firstOrNull?.nativeElement;
    return root == null ? null : getInjectorFromElementNode(root);
  }

  r.Router? _router() {
    final injector = _rootInjector();
    return injector == null ? null : getRouterInstance(injector);
  }

  /// `getRoutes` handler.
  void getRoutes() {
    final injector = _rootInjector();
    final router = injector == null ? null : getRouterInstance(injector);
    if (router == null) return;
    bus.emit(Topic.updateRouterTree, [
      [parseRoutes(router).toJson()]
    ]);
  }

  /// `getInjectorProviders` handler.
  void getInjectorProviders(p.SerializedInjector injector) {
    final resolved = injectors.injectorOf(injector.id);
    if (resolved == null) return;
    final records = serializeInjectorProviders(resolved, isEnvironment: injector.type == 'environment');
    bus.emit(Topic.latestInjectorProviders, [injector.toJson(), [for (final r in records) r.toJson()]]);
  }

  /// `logProvider` handler.
  void logProvider(p.SerializedInjector serializedInjector, p.SerializedProviderRecord provider) {
    final injector = injectors.injectorOf(serializedInjector.id);
    if (injector == null) return;
    final records = getInjectorProvidersSafe(injector);
    final index = provider.index;
    final selected = index is int
        ? [records[index]]
        : index is List
            ? [for (final i in index) records[i as int]]
            : const <debug.ProviderRecord>[];
    if (selected.isEmpty) return;
    Object? value;
    try {
      value = injector.get<Object?>(selected.first.token, optional: true);
    } on Object catch (e) {
      value = e;
    }
    _host.consoleLog({
      'injector': injector,
      selected.length == 1 ? 'provider' : 'providers': selected.length == 1 ? selected.first : selected,
      'value': value,
    }, group: serializedInjector.name);
  }

  /// `getTransferState` handler.
  void getTransferState() {
    final forest = manager.getIndexedDirectiveForest();
    if (forest.isEmpty) {
      bus.emit(Topic.transferStateData, [null]);
      return;
    }
    final merged = <String, Object?>{};
    var collected = false;
    for (final root in forest) {
      final el = root.nativeElement;
      if (el == null) continue;
      final injector = getInjectorFromElementNode(el);
      if (injector == null) continue;
      final data = debug.getTransferState(injector);
      merged.addAll((sanitizeObject(data) as Map).cast<String, Object?>());
      collected = true;
    }
    bus.emit(Topic.transferStateData, [collected ? merged : null]);
  }

  /// `getSignalGraph` handler.
  void getSignalGraph(p.ElementPosition element) {
    _lastSignalGraphElement = element;
    _componentSignalGraphs.clear();
    final node = queryDirectiveForest(element, manager.getIndexedDirectiveForest());
    final el = node?.nativeElement;
    final injector = node?.injector ?? (el == null ? null : getInjectorFromElementNode(el));
    if (injector == null) {
      bus.emit(Topic.latestSignalGraph, [null]);
      return;
    }
    bus.emit(Topic.latestSignalGraph, [_serializeGraph(debug.getSignalGraph(injector)).toJson()]);
  }

  p.DebugSignalGraph _serializeGraph(debug.DebugSignalGraph graph) => p.DebugSignalGraph(
        [for (final n in graph.nodes) serializeSignalNode(n)],
        [for (final e in graph.edges) p.DebugSignalGraphEdge(e.consumer, e.producer)],
      );

  /// `shutdown` handler.
  void shutdown() {
    _treeDirtyTimer?.cancel();
    if (capture.inProgress) capture.stop();
    for (final c in _cleanups) {
      c();
    }
    _cleanups.clear();
    profiler.destroy();
    _host.stopInspecting();
    _host.removeAllHighlights();
    bus.destroy();
  }
}

/// Angular's `initializeMessageBus` / `subscribeToClientEvents`.
DevToolsBackend subscribeToClientEvents(MessageBus bus, {DevToolsHost host = const HeadlessDevToolsHost()}) =>
    DevToolsBackend(bus, host: host);
