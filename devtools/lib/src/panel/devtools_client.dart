// State and protocol logic of the DevTools panel, independent of the view
// layer (so it runs on the VM in tests). Ports the behaviour of
// ng-devtools' FrameManager, DirectiveExplorer, ProfilerComponent,
// RouterTreeComponent, InjectorTreeComponent and TransferStateComponent at
// the protocol level; the ngx components in this folder render it.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/devtools_protocol.dart';

/// Top-level frame id (`TOP_LEVEL_FRAME_ID`).
const int topLevelFrameId = 0;

class Frame {
  Frame(this.id, this.name, this.url);
  final int id;
  final String name;
  final String url;
}

/// One visible row of the flattened component tree.
class TreeRow {
  TreeRow(this.node, this.position, this.depth, {required this.hasChildren, required this.expanded});
  final DevToolsNode node;
  final ElementPosition position;
  final int depth;
  final bool hasChildren;
  final bool expanded;

  String get key => position.join('.');

  /// Label shown in the tree (`app-root`, `div[MyDirective]`, `@for`).
  String get label {
    final cf = node.controlFlowBlock;
    if (cf != null) {
      final type = cf['type'];
      return type == ControlFlowBlockType.defer.index ? '@defer' : '@for';
    }
    final c = node.component;
    if (c != null) return c.name;
    return node.tagName ?? '';
  }

  List<String> get directiveNames => [for (final d in node.directives ?? const <DirectiveType>[]) d.name];
}

/// One visible row of the property explorer.
class PropertyRow {
  PropertyRow({
    required this.directive,
    required this.directiveIndex,
    required this.path,
    required this.descriptor,
    required this.depth,
    required this.expanded,
  });

  /// Directive (or component) name owning the property.
  final String directive;

  /// Index in the node's `directives`, null for the component.
  final int? directiveIndex;
  final List<String> path;
  final Descriptor descriptor;
  final int depth;
  final bool expanded;

  String get name => path.last;
  String get key => '$directive|${path.join('.')}';
}

/// One row of the profiler's directive breakdown for a frame.
class ProfileRow {
  ProfileRow(this.name, this.isComponent, this.depth, this.total, this.changeDetection, this.lifecycle, this.outputs);
  final String name;
  final bool isComponent;
  final int depth;
  final num total;
  final num changeDetection;
  final Map<String, num> lifecycle;
  final Map<String, num> outputs;
}

/// One visible row of the router tree.
class RouteRow {
  RouteRow(this.route, this.depth);
  final Route route;
  final int depth;
}

class DevToolsClient {
  DevToolsClient(this.bus, {this.inspectedTabId}) {
    _listen();
  }

  final MessageBus bus;

  /// `chrome.devtools.inspectedWindow.tabId` (null outside the extension).
  final int? inspectedTabId;
  final List<void Function()> _subscriptions = [];

  // ----- frames / availability -----

  final frames = signal<Map<int, Frame>>({});
  final selectedFrameId = signal<int?>(null);
  final availability = signal<NgAvailability?>(null);

  /// Last `log` messages and errors, newest last.
  final messages = signal<List<String>>([]);

  // ----- components -----

  final forest = signal<List<DevToolsNode>>([]);
  final selectedPosition = signal<ElementPosition?>(null);
  final properties = signal<Map<String, Properties>>({});
  final collapsed = signal<Set<String>>({});
  final expandedProps = signal<Set<String>>({});
  final inspecting = signal(false);
  final hoveredComponentId = signal<int?>(null);
  final signalGraph = signal<DebugSignalGraph?>(null);

  late final Signal<List<TreeRow>> treeRows = computed(() {
    final rows = <TreeRow>[];
    final closed = collapsed();
    void walk(List<DevToolsNode> nodes, ElementPosition parent, int depth) {
      for (var i = 0; i < nodes.length; i++) {
        final n = nodes[i];
        final pos = [...parent, i];
        final key = pos.join('.');
        final expanded = !closed.contains(key);
        rows.add(TreeRow(n, pos, depth, hasChildren: n.children.isNotEmpty, expanded: expanded));
        if (expanded) walk(n.children, pos, depth + 1);
      }
    }

    walk(forest(), const [], 0);
    return rows;
  });

  late final Signal<DevToolsNode?> selectedNode = computed(() {
    final pos = selectedPosition();
    return pos == null ? null : nodeAt(forest(), pos);
  });

  late final Signal<List<PropertyRow>> propertyRows = computed(() {
    final node = selectedNode();
    if (node == null) return const [];
    final open = expandedProps();
    final rows = <PropertyRow>[];
    for (final e in properties().entries) {
      final index = directiveIndexOf(node, e.key);
      void walk(Map<String, Descriptor> props, List<String> path, int depth) {
        for (final p in props.entries) {
          final childPath = [...path, p.key];
          final row = PropertyRow(
            directive: e.key,
            directiveIndex: index,
            path: childPath,
            descriptor: p.value,
            depth: depth,
            expanded: open.contains('${e.key}|${childPath.join('.')}'),
          );
          rows.add(row);
          if (row.expanded) {
            final nested = p.value.nested;
            if (nested is Map<String, Object?>) walk(nested.cast<String, Descriptor>(), childPath, depth + 1);
            if (nested is List<Object?>) {
              walk({for (var i = 0; i < nested.length; i++) '$i': nested[i] as Descriptor}, childPath, depth + 1);
            }
          }
        }
      }

      walk(e.value.props, const [], 0);
    }
    return rows;
  });

  // ----- profiler -----

  final recording = signal(false);
  final profilerFrames = signal<List<ProfilerFrame>>([]);
  final selectedFrameIndex = signal<int?>(null);

  late final Signal<List<ProfileRow>> profileRows = computed(() {
    final i = selectedFrameIndex();
    final frames = profilerFrames();
    if (i == null || i < 0 || i >= frames.length) return const [];
    return flattenProfile(frames[i]);
  });

  late final Signal<num> maxFrameDuration = computed(() {
    num m = 0;
    for (final f in profilerFrames()) {
      if (f.duration > m) m = f.duration;
    }
    return m;
  });

  // ----- router / injectors / transfer state -----

  final routes = signal<List<Route>>([]);

  late final Signal<List<RouteRow>> routeRows = computed(() {
    final rows = <RouteRow>[];
    void walk(List<Route> rs, int depth) {
      for (final r in rs) {
        rows.add(RouteRow(r, depth));
        walk(r.children ?? const [], depth + 1);
      }
    }

    walk(routes(), 0);
    return rows;
  });

  final selectedInjector = signal<SerializedInjector?>(null);
  final providers = signal<List<SerializedProviderRecord>>([]);
  final transferState = signal<Map<String, Object?>?>(null);
  final transferStateLoaded = signal(false);

  // ===== protocol =====

  void _on(String topic, TopicCallback cb) => _subscriptions.add(bus.on(topic, cb));

  void _listen() {
    _on(Topic.contentScriptConnected, (a) {
      final id = (a[0] as num).toInt();
      final url = '${a.length > 2 ? a[2] ?? '' : ''}';
      final hash = url.indexOf('#');
      frames.update((f) => {...f, id: Frame(id, '${a.length > 1 ? a[1] : ''}', hash < 0 ? url : url.substring(0, hash))});
      if (frames().length == 1) inspectFrame(id);
    });
    _on(Topic.contentScriptDisconnected, (a) {
      final id = (a[0] as num).toInt();
      if (!frames().containsKey(id)) return;
      frames.update((f) => {...f}..remove(id));
      if (frames().isEmpty) {
        selectedFrameId.set(null);
        _log('Angular DevTools is not connected to any frames.');
        return;
      }
      if (id == selectedFrameId()) {
        selectedFrameId.set(topLevelFrameId);
        inspectFrame(topLevelFrameId);
      }
    });
    _on(Topic.frameConnected, (a) {
      final id = (a[0] as num).toInt();
      if (frames().containsKey(id)) selectedFrameId.set(id);
      bus.emit(Topic.queryNgAvailability);
    });
    _on(Topic.ngAvailability, (a) {
      availability.set(NgAvailability.fromJson(_json(a[0])));
      refreshComponentTree();
    });
    _on(Topic.componentTreeDirty, (_) => refreshComponentTree());
    _on(Topic.latestComponentExplorerView, (a) {
      final view = ComponentExplorerView.fromJson(_json(a[0]));
      forest.set(view.forest);
      if (view.properties != null) properties.set(view.properties!);
      final pos = selectedPosition();
      if (pos != null && nodeAt(view.forest, pos) == null) {
        selectedPosition.set(null);
        properties.set({});
      }
    });
    _on(Topic.nestedProperties, (a) {
      final position = DirectivePosition.fromJson(_json(a[0]));
      final data = Properties.fromJson(_json(a[1]));
      final path = [for (final p in a[2] as List) '$p'];
      _mergeNested(position, data, path);
    });
    _on(Topic.highlightComponent, (a) => hoveredComponentId.set((a[0] as num).toInt()));
    _on(Topic.removeComponentHighlight, (_) => hoveredComponentId.set(null));
    _on(Topic.selectComponent, (a) {
      final id = (a[0] as num).toInt();
      final pos = positionOfComponentId(forest(), id);
      if (pos != null) selectNode(pos);
      setInspecting(false);
    });
    _on(Topic.sendProfilerChunk, (a) => _addFrame(ProfilerFrame.fromJson(_json(a[0]))));
    _on(Topic.profilerResults, (a) {
      _addFrame(ProfilerFrame.fromJson(_json(a[0])));
      recording.set(false);
    });
    _on(Topic.updateRouterTree, (a) {
      routes.set([for (final r in a[0] as List) Route.fromJson(_json(r))]);
    });
    _on(Topic.latestInjectorProviders, (a) {
      final injector = SerializedInjector.fromJson(_json(a[0]));
      if (selectedInjector()?.id != injector.id) return;
      providers.set([for (final p in a[1] as List) SerializedProviderRecord.fromJson(_json(p))]);
    });
    _on(Topic.transferStateData, (a) {
      final data = a.isEmpty ? null : a[0];
      transferState.set(data == null ? null : _json(data));
      transferStateLoaded.set(true);
    });
    _on(Topic.latestSignalGraph, (a) {
      final g = a.isEmpty ? null : a[0];
      signalGraph.set(g == null ? null : DebugSignalGraph.fromJson(_json(g)));
    });
    _on(Topic.log, (a) {
      final m = _json(a[0]);
      _log('[${m['level']}] ${m['message']}');
    });
  }

  static Json _json(Object? v) => (v as Map).cast<String, Object?>();

  void _log(String m) => messages.update((l) => [...l, m]);

  void _addFrame(ProfilerFrame f) {
    profilerFrames.update((l) => [...l, f]);
    selectedFrameIndex.set(profilerFrames().length - 1);
  }

  // ----- frames -----

  /// Asks the background to route messages to [frameId] (`inspectFrame`).
  void inspectFrame(int frameId) {
    final tab = inspectedTabId;
    if (tab == null) return;
    selectedFrameId.set(null);
    bus.emit(Topic.enableFrameConnection, [frameId, tab]);
  }

  // ----- components -----

  void refreshComponentTree() {
    final pos = selectedPosition();
    bus.emit(Topic.getLatestComponentExplorerView, [
      if (pos != null) ComponentExplorerViewQuery(pos, const PropertyQuery.all()).toJson(),
    ]);
  }

  void toggleCollapsed(TreeRow row) {
    collapsed.update((s) => s.contains(row.key) ? ({...s}..remove(row.key)) : {...s, row.key});
  }

  void selectNode(ElementPosition position) {
    selectedPosition.set(position);
    expandedProps.set({});
    selectedInjector.set(null);
    providers.set([]);
    signalGraph.set(null);
    bus.emit(Topic.setSelectedComponent, [position]);
    refreshComponentTree();
  }

  void highlight(ElementPosition position) => bus.emit(Topic.createHighlightOverlay, [position]);

  void removeHighlight() => bus.emit(Topic.removeHighlightOverlay);

  void setInspecting(bool on) {
    if (inspecting() == on) return;
    inspecting.set(on);
    bus.emit(on ? Topic.inspectorStart : Topic.inspectorEnd);
  }

  void toggleProperty(PropertyRow row) {
    final key = row.key;
    if (expandedProps().contains(key)) {
      expandedProps.update((s) => {...s}..remove(key));
      return;
    }
    expandedProps.update((s) => {...s, key});
    if (!row.descriptor.hasValue || row.descriptor.nested == null) {
      final pos = selectedPosition();
      if (pos == null) return;
      bus.emit(Topic.getNestedProperties, [DirectivePosition(pos, row.directiveIndex).toJson(), row.path]);
    }
  }

  void _mergeNested(DirectivePosition position, Properties data, List<String> path) {
    if (path.isEmpty || !_samePosition(position.element, selectedPosition())) return;
    final node = selectedNode();
    if (node == null) return;
    final name = directiveNameAt(node, position.directive);
    final props = properties()[name];
    if (name == null || props == null) return;
    Descriptor? d = props.props[path.first];
    for (final key in path.skip(1)) {
      final nested = d?.nested;
      if (nested is Map<String, Object?>) {
        d = nested[key] as Descriptor?;
      } else if (nested is List<Object?>) {
        final i = int.tryParse(key);
        d = i == null || i >= nested.length ? null : nested[i] as Descriptor?;
      } else {
        d = null;
      }
    }
    if (d == null) return;
    d.value = d.type == PropType.array
        ? [for (var i = 0; i < data.props.length; i++) data.props['$i']]
        : data.props;
    d.hasValue = true;
    properties.update((p) => {...p});
  }

  /// Sends `updateState` for an edited property and refreshes the view.
  void updateProperty(PropertyRow row, Object? newValue) {
    final pos = selectedPosition();
    if (pos == null) return;
    bus.emit(Topic.updateState, [UpdatedStateData(DirectivePosition(pos, row.directiveIndex), row.path, newValue).toJson()]);
    refreshComponentTree();
  }

  void logValue(PropertyRow? row, int? directiveIndex) {
    final pos = selectedPosition();
    if (pos == null) return;
    bus.emit(Topic.logValue, [
      {'directiveId': DirectivePosition(pos, row?.directiveIndex ?? directiveIndex).toJson(), 'keyPath': row?.path}
    ]);
  }

  void loadSignalGraph() {
    final pos = selectedPosition();
    if (pos != null) bus.emit(Topic.getSignalGraph, [pos]);
  }

  // ----- profiler -----

  void startProfiling() {
    profilerFrames.set([]);
    selectedFrameIndex.set(null);
    recording.set(true);
    bus.emit(Topic.startProfiling);
  }

  void stopProfiling() => bus.emit(Topic.stopProfiling);

  // ----- router -----

  void loadRoutes() => bus.emit(Topic.getRoutes);

  void navigate(String path) => bus.emit(Topic.navigateRoute, [path]);

  // ----- injectors -----

  void selectInjector(SerializedInjector injector) {
    selectedInjector.set(injector);
    providers.set([]);
    bus.emit(Topic.getInjectorProviders, [injector.toJson()]);
  }

  void logProvider(SerializedProviderRecord provider) {
    final injector = selectedInjector();
    if (injector != null) bus.emit(Topic.logProvider, [injector.toJson(), provider.toJson()]);
  }

  // ----- transfer state -----

  void loadTransferState() => bus.emit(Topic.getTransferState);

  void dispose() {
    for (final s in _subscriptions) {
      s();
    }
    _subscriptions.clear();
  }
}

// ----- pure helpers (tested) -----

bool _samePosition(List<int> a, List<int>? b) {
  if (b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

DevToolsNode? nodeAt(List<DevToolsNode> forest, ElementPosition position) {
  DevToolsNode? node;
  var level = forest;
  for (final i in position) {
    if (i < 0 || i >= level.length) return null;
    node = level[i];
    level = node.children;
  }
  return node;
}

ElementPosition? positionOfComponentId(List<DevToolsNode> forest, int id) {
  ElementPosition? walk(List<DevToolsNode> nodes, ElementPosition parent) {
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      final pos = [...parent, i];
      if (n.component?.id == id || (n.directives?.any((d) => d.id == id) ?? false)) return pos;
      final r = walk(n.children, pos);
      if (r != null) return r;
    }
    return null;
  }

  return walk(forest, const []);
}

/// Index of directive [name] in [node]'s directives, null for its component.
int? directiveIndexOf(DevToolsNode node, String name) {
  if (node.component?.name == name) return null;
  final dirs = node.directives ?? const <DirectiveType>[];
  for (var i = 0; i < dirs.length; i++) {
    if (dirs[i].name == name) return i;
  }
  return null;
}

String? directiveNameAt(DevToolsNode node, int? index) {
  if (index == null) return node.component?.name;
  final dirs = node.directives ?? const <DirectiveType>[];
  return index < dirs.length ? dirs[index].name : null;
}

/// Parses the text typed in the property editor for a value of [type]
/// (the panel's equivalent of ng-devtools' property-editor parsing).
Object? parseEditedValue(String text, PropType type) {
  final t = text.trim();
  switch (type) {
    case PropType.number:
      return num.tryParse(t) ?? text;
    case PropType.boolean:
      return t == 'true' ? true : (t == 'false' ? false : text);
    case PropType.string:
      return text;
    default:
      if (t == 'null') return null;
      if (t == 'true') return true;
      if (t == 'false') return false;
      final n = num.tryParse(t);
      if (n != null) return n;
      if (t.length >= 2 && (t.startsWith('"') && t.endsWith('"') || t.startsWith("'") && t.endsWith("'"))) {
        return t.substring(1, t.length - 1);
      }
      return text;
  }
}

/// Flattens a profiler frame into rows (depth-first, positions ignored).
List<ProfileRow> flattenProfile(ProfilerFrame frame) {
  final rows = <ProfileRow>[];
  void walk(List<ElementProfile?> elements, int depth) {
    for (final e in elements) {
      if (e == null) continue;
      for (final d in e.directives) {
        num total = d.changeDetection ?? 0;
        for (final v in d.lifecycle.values) {
          total += v;
        }
        for (final v in d.outputs.values) {
          total += v;
        }
        rows.add(ProfileRow(d.name, d.isComponent, depth, total, d.changeDetection ?? 0, d.lifecycle, d.outputs));
      }
      walk(e.children, depth + 1);
    }
  }

  walk(frame.directives, 0);
  return rows;
}
