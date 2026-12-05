// Port of angular/devtools/projects/protocol/src/lib/messages.ts.
//
// The DevTools protocol travels through `window.postMessage` and Chrome
// ports, i.e. as structured-clone/JSON data. Every model here converts to
// and from exactly the JSON shape Angular DevTools uses, so the ngx backend
// and UI are wire-compatible with Angular's.
library;

typedef Json = Map<String, Object?>;

List<int> _intList(Object? v) => [for (final e in (v as List? ?? const [])) (e as num).toInt()];

/// `ElementPosition`: indexes from a forest root down to a node.
typedef ElementPosition = List<int>;

// ---------------------------------------------------------------------------
// Signals
// ---------------------------------------------------------------------------

class DebugSignalGraphNode {
  const DebugSignalGraphNode({
    required this.id,
    required this.kind,
    required this.epoch,
    this.label,
    required this.preview,
    required this.debuggable,
    this.watched = false,
  });

  factory DebugSignalGraphNode.fromJson(Json j) => DebugSignalGraphNode(
        id: j['id'] as String,
        kind: j['kind'] as String,
        epoch: (j['epoch'] as num).toInt(),
        label: j['label'] as String?,
        preview: Descriptor.fromJson((j['preview'] as Map).cast<String, Object?>()),
        debuggable: j['debuggable'] == true,
        watched: j['watched'] == true,
      );

  final String id;

  /// `ReactiveNodeKind`: signal, computed, effect, template, linkedSignal,
  /// afterRenderEffectPhase, childSignalProp, unknown.
  final String kind;
  final int epoch;
  final String? label;
  final Descriptor preview;
  final bool debuggable;
  final bool watched;

  Json toJson() => {
        'id': id,
        'kind': kind,
        'epoch': epoch,
        if (label != null) 'label': label,
        'preview': preview.toJson(),
        'debuggable': debuggable,
        'watched': watched,
      };
}

class DebugSignalGraphEdge {
  const DebugSignalGraphEdge(this.consumer, this.producer);

  factory DebugSignalGraphEdge.fromJson(Json j) =>
      DebugSignalGraphEdge((j['consumer'] as num).toInt(), (j['producer'] as num).toInt());

  /// Index in `nodes` of the consumer.
  final int consumer;

  /// Index in `nodes` of the producer.
  final int producer;

  Json toJson() => {'consumer': consumer, 'producer': producer};
}

class DebugSignalGraph {
  const DebugSignalGraph(this.nodes, this.edges);

  factory DebugSignalGraph.fromJson(Json j) => DebugSignalGraph(
        [for (final n in j['nodes'] as List) DebugSignalGraphNode.fromJson((n as Map).cast())],
        [for (final e in j['edges'] as List) DebugSignalGraphEdge.fromJson((e as Map).cast())],
      );

  final List<DebugSignalGraphNode> nodes;
  final List<DebugSignalGraphEdge> edges;

  Json toJson() => {
        'nodes': [for (final n in nodes) n.toJson()],
        'edges': [for (final e in edges) e.toJson()],
      };
}

/// `SignalNodePosition`: [locator] is an [ElementPosition] (component
/// signal graph) or a [DebugSignalGraphNode] (transitive deps graph).
class SignalNodePosition {
  const SignalNodePosition({required this.locator, required this.signalId});

  factory SignalNodePosition.fromJson(Json j) {
    final l = j['locator'];
    return SignalNodePosition(
      locator: l is List ? _intList(l) : DebugSignalGraphNode.fromJson((l as Map).cast()),
      signalId: j['signalId'] as String,
    );
  }

  final Object locator;
  final String signalId;

  Json toJson() => {
        'locator': locator is DebugSignalGraphNode ? (locator as DebugSignalGraphNode).toJson() : locator,
        'signalId': signalId,
      };
}

// ---------------------------------------------------------------------------
// Component tree
// ---------------------------------------------------------------------------

class DirectiveType {
  const DirectiveType({required this.name, required this.id});

  factory DirectiveType.fromJson(Json j) => DirectiveType(name: j['name'] as String, id: (j['id'] as num).toInt());

  final String name;
  final int id;

  Json toJson() => {'name': name, 'id': id};
}

class ComponentType {
  const ComponentType({required this.name, required this.isElement, required this.id, this.instanceId});

  factory ComponentType.fromJson(Json j) => ComponentType(
        name: j['name'] as String,
        isElement: j['isElement'] == true,
        id: (j['id'] as num).toInt(),
        instanceId: (j['instanceId'] as num?)?.toInt(),
      );

  final String name;
  final bool isElement;
  final int id;
  final int? instanceId;

  Json toJson() => {'name': name, 'isElement': isElement, 'id': id, if (instanceId != null) 'instanceId': instanceId};
}

/// `ControlFlowBlockType`.
enum ControlFlowBlockType { defer, forBlock }

/// `ChangeDetection` strings.
abstract final class ChangeDetection {
  static const onPush = 'ng-on-push';
  static const eager = 'ng-eager';
  static const acxOnPush = 'acx-on-push';
  static const acxDefault = 'acx-default';
}

/// A node of the serialized component forest (`DevToolsNode` as sent by
/// `prepareForestForSerialization`).
class DevToolsNode {
  DevToolsNode({
    this.tagName,
    this.directives,
    this.component,
    this.children = const [],
    this.resolutionPath,
    this.hydration,
    this.controlFlowBlock,
    this.isStatic = false,
    this.changeDetection,
    this.hasNativeElement = false,
  });

  factory DevToolsNode.fromJson(Json j) => DevToolsNode(
        tagName: j['tagName'] as String?,
        directives: (j['directives'] as List?)?.map((d) => DirectiveType.fromJson((d as Map).cast())).toList(),
        component: j['component'] == null ? null : ComponentType.fromJson((j['component'] as Map).cast()),
        children: [for (final c in j['children'] as List? ?? const []) DevToolsNode.fromJson((c as Map).cast())],
        resolutionPath:
            (j['resolutionPath'] as List?)?.map((d) => SerializedInjector.fromJson((d as Map).cast())).toList(),
        hydration: (j['hydration'] as Map?)?.cast(),
        controlFlowBlock: (j['controlFlowBlock'] as Map?)?.cast(),
        isStatic: j['static'] == true,
        changeDetection: j['changeDetection'] as String?,
        hasNativeElement: j['hasNativeElement'] == true,
      );

  final String? tagName;
  final List<DirectiveType>? directives;
  final ComponentType? component;
  final List<DevToolsNode> children;
  final List<SerializedInjector>? resolutionPath;

  /// `HydrationStatus` (`{status: 'hydrated'|'skipped'|'dehydrated'|'mismatched', ...}`).
  final Json? hydration;

  /// `ControlFlowBlock` (`DeferBlock` / `ForLoopBlock`) JSON.
  final Json? controlFlowBlock;

  /// `static`.
  final bool isStatic;
  final String? changeDetection;
  final bool hasNativeElement;

  Json toJson() => {
        if (tagName != null) 'tagName': tagName,
        if (directives != null) 'directives': [for (final d in directives!) d.toJson()],
        'component': component?.toJson(),
        'children': [for (final c in children) c.toJson()],
        if (resolutionPath != null) 'resolutionPath': [for (final r in resolutionPath!) r.toJson()],
        if (hydration != null) 'hydration': hydration,
        'controlFlowBlock': controlFlowBlock,
        'static': isStatic,
        if (changeDetection != null) 'changeDetection': changeDetection,
        'hasNativeElement': hasNativeElement,
      };
}

// ---------------------------------------------------------------------------
// Dependency injection
// ---------------------------------------------------------------------------

class SerializedInjector {
  const SerializedInjector({required this.id, required this.name, required this.type, this.node, this.providers});

  factory SerializedInjector.fromJson(Json j) => SerializedInjector(
        id: j['id'] as String,
        name: j['name'] as String,
        type: j['type'] as String,
        node: j['node'] == null ? null : DevToolsNode.fromJson((j['node'] as Map).cast()),
        providers: (j['providers'] as num?)?.toInt(),
      );

  final String id;
  final String name;

  /// 'imported-module' | 'environment' | 'element' | 'null' | 'hidden'.
  final String type;
  final DevToolsNode? node;
  final int? providers;

  Json toJson() => {
        'id': id,
        'name': name,
        'type': type,
        if (node != null) 'node': node!.toJson(),
        if (providers != null) 'providers': providers,
      };
}

class SerializedProviderRecord {
  const SerializedProviderRecord({
    required this.token,
    required this.type,
    required this.multi,
    required this.isViewProvider,
    this.index,
    this.importPath,
  });

  factory SerializedProviderRecord.fromJson(Json j) => SerializedProviderRecord(
        token: j['token'] as String,
        type: j['type'] as String,
        multi: j['multi'] == true,
        isViewProvider: j['isViewProvider'] == true,
        index: j['index'] is List ? _intList(j['index']) : (j['index'] as num?)?.toInt(),
        importPath: (j['importPath'] as List?)?.cast<String>(),
      );

  final String token;

  /// 'type' | 'existing' | 'class' | 'value' | 'factory' | 'multi' | 'internal'.
  final String type;
  final bool multi;
  final bool isViewProvider;

  /// `int` or `List<int>` (multi providers).
  final Object? index;
  final List<String>? importPath;

  Json toJson() => {
        'token': token,
        'type': type,
        'multi': multi,
        'isViewProvider': isViewProvider,
        if (index != null) 'index': index,
        if (importPath != null) 'importPath': importPath,
      };
}

class SerializedInjectedService {
  const SerializedInjectedService({
    required this.token,
    required this.value,
    required this.position,
    this.flags,
    this.resolutionPath,
  });

  factory SerializedInjectedService.fromJson(Json j) => SerializedInjectedService(
        token: j['token'] as String,
        value: j['value'] as String,
        position: _intList(j['position']),
        flags: (j['flags'] as Map?)?.cast(),
        resolutionPath:
            (j['resolutionPath'] as List?)?.map((d) => SerializedInjector.fromJson((d as Map).cast())).toList(),
      );

  final String token;
  final String value;
  final List<int> position;

  /// `InjectOptions` (`{optional, skipSelf, self, host}`).
  final Json? flags;
  final List<SerializedInjector>? resolutionPath;

  Json toJson() => {
        'token': token,
        'value': value,
        'position': position,
        if (flags != null) 'flags': flags,
        if (resolutionPath != null) 'resolutionPath': [for (final r in resolutionPath!) r.toJson()],
      };
}

// ---------------------------------------------------------------------------
// Properties
// ---------------------------------------------------------------------------

/// `PropType` (indexes match Angular's numeric enum).
enum PropType {
  number,
  string,
  nullType,
  undefined,
  symbol,
  htmlNode,
  boolean,
  bigInt,
  function,
  object,
  date,
  array,
  set,
  map,
  unknown,
  error,
}

/// `ContainerType`: 'WritableSignal' | 'ReadonlySignal' | null.
abstract final class ContainerType {
  static const writableSignal = 'WritableSignal';
  static const readonlySignal = 'ReadonlySignal';
}

/// `Descriptor`: what the property tree shows for one value.
class Descriptor {
  Descriptor({
    required this.expandable,
    this.value,
    this.hasValue = false,
    required this.editable,
    required this.type,
    required this.preview,
    this.containerType,
  });

  factory Descriptor.fromJson(Json j) {
    final v = j['value'];
    return Descriptor(
      expandable: j['expandable'] == true,
      hasValue: j.containsKey('value'),
      value: v,
      editable: j['editable'] == true,
      type: PropType.values[(j['type'] as num).toInt()],
      preview: j['preview'] as String? ?? '',
      containerType: j['containerType'] as String?,
    );
  }

  final bool expandable;

  /// For expandable values: a `List<Descriptor>` (arrays) or
  /// `Map<String, Descriptor>` (objects) once loaded; otherwise the raw
  /// JSON value.
  Object? value;

  /// Whether `value` is present (Angular omits the key otherwise).
  bool hasValue;
  final bool editable;
  final PropType type;
  final String preview;
  final String? containerType;

  /// Nested descriptors when [value] holds them.
  Object? get nested {
    final v = value;
    if (!expandable && type != PropType.array && type != PropType.object) return null;
    Descriptor of(Object? e) => e is Descriptor ? e : Descriptor.fromJson((e as Map).cast());
    if (v is List) return <Descriptor>[for (final e in v) of(e)];
    if (v is Map) return <String, Descriptor>{for (final e in v.entries) '${e.key}': of(e.value)};
    return null;
  }

  Json toJson() => {
        'expandable': expandable,
        if (hasValue) 'value': _valueToJson(value),
        'editable': editable,
        'type': type.index,
        'preview': preview,
        'containerType': containerType,
      };

  static Object? _valueToJson(Object? v) {
    if (v is Descriptor) return v.toJson();
    if (v is List) return [for (final e in v) _valueToJson(e)];
    if (v is Map) return {for (final e in v.entries) '${e.key}': _valueToJson(e.value)};
    return v;
  }
}

/// `Properties`: the props of one directive plus its metadata.
class Properties {
  Properties({required this.props, this.metadata});

  factory Properties.fromJson(Json j) => Properties(
        props: {
          for (final e in (j['props'] as Map? ?? const {}).entries)
            '${e.key}': Descriptor.fromJson((e.value as Map).cast())
        },
        metadata: (j['metadata'] as Map?)?.cast(),
      );

  final Map<String, Descriptor> props;

  /// `DirectiveMetadata` JSON (`{framework, name, inputs, outputs,
  /// encapsulation, changeDetection, dependencies}`).
  final Json? metadata;

  Json toJson() => {
        'props': {for (final e in props.entries) e.key: e.value.toJson()},
        if (metadata != null) 'metadata': metadata,
      };
}

/// `ɵFramework`.
abstract final class Framework {
  static const angular = 'angular';
  static const acx = 'acx';
  static const wiz = 'wiz';
}

class DirectivePosition {
  const DirectivePosition(this.element, [this.directive]);

  factory DirectivePosition.fromJson(Json j) =>
      DirectivePosition(_intList(j['element']), (j['directive'] as num?)?.toInt());

  final ElementPosition element;
  final int? directive;

  Json toJson() => {'element': element, if (directive != null) 'directive': directive};
}

class NestedProp {
  const NestedProp(this.name, this.children);

  factory NestedProp.fromJson(Json j) => NestedProp(
      j['name'] as Object, [for (final c in j['children'] as List? ?? const []) NestedProp.fromJson((c as Map).cast())]);

  /// `String` or `int`.
  final Object name;
  final List<NestedProp> children;

  Json toJson() => {
        'name': name,
        'children': [for (final c in children) c.toJson()]
      };
}

/// `PropertyQueryTypes`.
enum PropertyQueryTypes { all, specified }

class PropertyQuery {
  const PropertyQuery.all()
      : type = PropertyQueryTypes.all,
        properties = const {};
  const PropertyQuery.specified(this.properties) : type = PropertyQueryTypes.specified;

  factory PropertyQuery.fromJson(Json j) {
    final type = PropertyQueryTypes.values[(j['type'] as num).toInt()];
    if (type == PropertyQueryTypes.all) return const PropertyQuery.all();
    return PropertyQuery.specified({
      for (final e in (j['properties'] as Map? ?? const {}).entries)
        '${e.key}': [for (final p in e.value as List) NestedProp.fromJson((p as Map).cast())]
    });
  }

  final PropertyQueryTypes type;

  /// `ComponentExplorerViewProperties`: directive name to selected props.
  final Map<String, List<NestedProp>> properties;

  Json toJson() => {
        'type': type.index,
        if (type == PropertyQueryTypes.specified)
          'properties': {
            for (final e in properties.entries) e.key: [for (final p in e.value) p.toJson()]
          },
      };
}

class ComponentExplorerViewQuery {
  const ComponentExplorerViewQuery(this.selectedElement, this.propertyQuery);

  factory ComponentExplorerViewQuery.fromJson(Json j) => ComponentExplorerViewQuery(
      _intList(j['selectedElement']), PropertyQuery.fromJson((j['propertyQuery'] as Map).cast()));

  final ElementPosition selectedElement;
  final PropertyQuery propertyQuery;

  Json toJson() => {'selectedElement': selectedElement, 'propertyQuery': propertyQuery.toJson()};
}

class ComponentExplorerView {
  const ComponentExplorerView(this.forest, [this.properties]);

  factory ComponentExplorerView.fromJson(Json j) => ComponentExplorerView(
        [for (final n in j['forest'] as List? ?? const []) DevToolsNode.fromJson((n as Map).cast())],
        j['properties'] == null
            ? null
            : {
                for (final e in (j['properties'] as Map).entries)
                  '${e.key}': Properties.fromJson((e.value as Map).cast())
              },
      );

  final List<DevToolsNode> forest;

  /// `DirectivesProperties`: directive name to its properties.
  final Map<String, Properties>? properties;

  Json toJson() => {
        'forest': [for (final n in forest) n.toJson()],
        if (properties != null) 'properties': {for (final e in properties!.entries) e.key: e.value.toJson()},
      };
}

// ---------------------------------------------------------------------------
// Profiler
// ---------------------------------------------------------------------------

/// Lifecycle hook names of `LifecycleProfile`.
const List<String> lifecycleHookNames = [
  'ngOnInit',
  'ngOnDestroy',
  'ngOnChanges',
  'ngDoCheck',
  'ngAfterContentInit',
  'ngAfterContentChecked',
  'ngAfterViewInit',
  'ngAfterViewChecked',
];

class DirectiveProfile {
  DirectiveProfile({
    required this.name,
    required this.isElement,
    required this.isComponent,
    Map<String, num>? lifecycle,
    Map<String, num>? outputs,
    this.changeDetection,
  })  : lifecycle = lifecycle ?? {},
        outputs = outputs ?? {};

  factory DirectiveProfile.fromJson(Json j) => DirectiveProfile(
        name: j['name'] as String,
        isElement: j['isElement'] == true,
        isComponent: j['isComponent'] == true,
        lifecycle: (j['lifecycle'] as Map? ?? const {}).map((k, v) => MapEntry('$k', v as num)),
        outputs: (j['outputs'] as Map? ?? const {}).map((k, v) => MapEntry('$k', v as num)),
        changeDetection: j['changeDetection'] as num?,
      );

  final String name;
  final bool isElement;
  final bool isComponent;

  /// `LifecycleProfile`: hook name to accumulated milliseconds.
  final Map<String, num> lifecycle;

  /// `OutputProfile`: output name to accumulated milliseconds.
  final Map<String, num> outputs;
  num? changeDetection;

  Json toJson() => {
        'name': name,
        'isElement': isElement,
        'isComponent': isComponent,
        'lifecycle': lifecycle,
        'outputs': outputs,
        if (changeDetection != null) 'changeDetection': changeDetection,
      };
}

class ElementProfile {
  ElementProfile({List<DirectiveProfile>? directives, List<ElementProfile?>? children, this.type = 'element'})
      : directives = directives ?? [],
        children = children ?? [];

  factory ElementProfile.fromJson(Json j) => ElementProfile(
        directives: [for (final d in j['directives'] as List? ?? const []) DirectiveProfile.fromJson((d as Map).cast())],
        children: [
          for (final c in j['children'] as List? ?? const []) c == null ? null : ElementProfile.fromJson((c as Map).cast())
        ],
        type: j['type'] as String? ?? 'element',
      );

  final List<DirectiveProfile> directives;

  /// Sparse like Angular's (positions index into it; holes are null).
  final List<ElementProfile?> children;

  /// 'element' | 'defer' | 'for'.
  final String type;

  Json toJson() => {
        'directives': [for (final d in directives) d.toJson()],
        'children': [for (final c in children) c?.toJson()],
        'type': type,
      };
}

class ProfilerFrame {
  ProfilerFrame({required this.source, required this.duration, List<ElementProfile?>? directives})
      : directives = directives ?? [];

  factory ProfilerFrame.fromJson(Json j) => ProfilerFrame(
        source: j['source'] as String? ?? '',
        duration: j['duration'] as num? ?? 0,
        directives: [
          for (final c in j['directives'] as List? ?? const [])
            c == null ? null : ElementProfile.fromJson((c as Map).cast())
        ],
      );

  final String source;
  final num duration;

  /// Sparse, indexed by root position.
  final List<ElementProfile?> directives;

  Json toJson() => {
        'source': source,
        'duration': duration,
        'directives': [for (final d in directives) d?.toJson()],
      };
}

class UpdatedStateData {
  const UpdatedStateData(this.directiveId, this.keyPath, this.newValue);

  factory UpdatedStateData.fromJson(Json j) => UpdatedStateData(
      DirectivePosition.fromJson((j['directiveId'] as Map).cast()), (j['keyPath'] as List).cast<String>(), j['newValue']);

  final DirectivePosition directiveId;
  final List<String> keyPath;
  final Object? newValue;

  Json toJson() => {'directiveId': directiveId.toJson(), 'keyPath': keyPath, 'newValue': newValue};
}

// ---------------------------------------------------------------------------
// Router
// ---------------------------------------------------------------------------

class Route {
  Route({
    this.name,
    this.hash,
    this.specificity,
    this.handler,
    this.pathMatch,
    this.canActivateGuards,
    this.canActivateChildGuards,
    this.canMatchGuards,
    this.canDeactivateGuards,
    this.providers,
    this.title,
    this.children,
    this.data,
    this.resolvers,
    required this.path,
    required this.component,
    this.redirectTo,
    required this.isActive,
    required this.isAux,
    required this.isLazy,
    this.matcher,
    this.runGuardsAndResolvers,
  });

  factory Route.fromJson(Json j) {
    List<String>? strings(String k) => (j[k] as List?)?.cast<String>();
    return Route(
      name: j['name'] as String?,
      hash: j['hash'] as String?,
      specificity: j['specificity'] as String?,
      handler: j['handler'] as String?,
      pathMatch: j['pathMatch'] as String?,
      canActivateGuards: strings('canActivateGuards'),
      canActivateChildGuards: strings('canActivateChildGuards'),
      canMatchGuards: strings('canMatchGuards'),
      canDeactivateGuards: strings('canDeactivateGuards'),
      providers: strings('providers'),
      title: j['title'] as String?,
      children: (j['children'] as List?)?.map((c) => Route.fromJson((c as Map).cast())).toList(),
      data: (j['data'] as Map?)?.cast(),
      resolvers: (j['resolvers'] as Map?)?.cast(),
      path: j['path'] as String? ?? '',
      component: j['component'] as String? ?? '',
      redirectTo: j['redirectTo'] as String?,
      isActive: j['isActive'] == true,
      isAux: j['isAux'] == true,
      isLazy: j['isLazy'] == true,
      matcher: j['matcher'] as String?,
      runGuardsAndResolvers: j['runGuardsAndResolvers'] as String?,
    );
  }

  final String? name;
  final String? hash;
  final String? specificity;
  final String? handler;
  final String? pathMatch;
  final List<String>? canActivateGuards;
  final List<String>? canActivateChildGuards;
  final List<String>? canMatchGuards;
  final List<String>? canDeactivateGuards;
  final List<String>? providers;
  String? title;
  List<Route>? children;
  Json? data;
  Map<String, String>? resolvers;
  String path;
  final String component;
  String? redirectTo;
  final bool isActive;
  final bool isAux;
  final bool isLazy;
  String? matcher;
  String? runGuardsAndResolvers;

  Json toJson() => {
        if (name != null) 'name': name,
        if (hash != null) 'hash': hash,
        if (specificity != null) 'specificity': specificity,
        if (handler != null) 'handler': handler,
        if (pathMatch != null) 'pathMatch': pathMatch,
        if (canActivateGuards != null) 'canActivateGuards': canActivateGuards,
        if (canActivateChildGuards != null) 'canActivateChildGuards': canActivateChildGuards,
        if (canMatchGuards != null) 'canMatchGuards': canMatchGuards,
        if (canDeactivateGuards != null) 'canDeactivateGuards': canDeactivateGuards,
        if (providers != null) 'providers': providers,
        if (title != null) 'title': title,
        if (children != null) 'children': [for (final c in children!) c.toJson()],
        if (data != null) 'data': data,
        if (resolvers != null) 'resolvers': resolvers,
        'path': path,
        'component': component,
        if (redirectTo != null) 'redirectTo': redirectTo,
        'isActive': isActive,
        'isAux': isAux,
        'isLazy': isLazy,
        if (matcher != null) 'matcher': matcher,
        if (runGuardsAndResolvers != null) 'runGuardsAndResolvers': runGuardsAndResolvers,
      };
}

// ---------------------------------------------------------------------------
// Detection, availability and config
// ---------------------------------------------------------------------------

class AngularDetection {
  const AngularDetection({
    required this.isIvy,
    required this.isAngular,
    required this.isDebugMode,
    required this.isSupportedAngularVersion,
  });

  factory AngularDetection.fromJson(Json j) => AngularDetection(
        isIvy: j['isIvy'] == true,
        isAngular: j['isAngular'] == true,
        isDebugMode: j['isDebugMode'] == true,
        isSupportedAngularVersion: j['isSupportedAngularVersion'] == true,
      );

  final bool isIvy;
  final bool isAngular;
  final bool isDebugMode;
  final bool isSupportedAngularVersion;

  Json toJson() => {
        'isAngularDevTools': true,
        'isIvy': isIvy,
        'isAngular': isAngular,
        'isDebugMode': isDebugMode,
        'isSupportedAngularVersion': isSupportedAngularVersion,
      };
}

class SupportedApis {
  const SupportedApis({
    this.profiler = false,
    this.dependencyInjection = false,
    this.routes = false,
    this.signals = false,
    this.transferState = false,
    this.signalPropertiesInspection = false,
    this.signalWatch = false,
    this.transitiveSignalDepsInspection = false,
  });

  factory SupportedApis.fromJson(Json j) => SupportedApis(
        profiler: j['profiler'] == true,
        dependencyInjection: j['dependencyInjection'] == true,
        routes: j['routes'] == true,
        signals: j['signals'] == true,
        transferState: j['transferState'] == true,
        signalPropertiesInspection: j['signalPropertiesInspection'] == true,
        signalWatch: j['signalWatch'] == true,
        transitiveSignalDepsInspection: j['transitiveSignalDepsInspection'] == true,
      );

  final bool profiler;
  final bool dependencyInjection;
  final bool routes;
  final bool signals;
  final bool transferState;
  final bool signalPropertiesInspection;
  final bool signalWatch;
  final bool transitiveSignalDepsInspection;

  Json toJson() => {
        'profiler': profiler,
        'dependencyInjection': dependencyInjection,
        'routes': routes,
        'signals': signals,
        'transferState': transferState,
        'signalPropertiesInspection': signalPropertiesInspection,
        'signalWatch': signalWatch,
        'transitiveSignalDepsInspection': transitiveSignalDepsInspection,
      };
}

/// Payload of `ngAvailability`.
class NgAvailability {
  const NgAvailability({
    required this.version,
    required this.devMode,
    required this.ivy,
    required this.hydration,
    this.supportedApis,
  });

  factory NgAvailability.fromJson(Json j) => NgAvailability(
        version: j['version'] as String?,
        devMode: j['devMode'] == true,
        ivy: j['ivy'] == true,
        hydration: j['hydration'] == true,
        supportedApis:
            j['supportedApis'] == null ? null : SupportedApis.fromJson((j['supportedApis'] as Map).cast()),
      );

  final String? version;
  final bool devMode;
  final bool ivy;
  final bool hydration;
  final SupportedApis? supportedApis;

  Json toJson() => {
        'version': version,
        'devMode': devMode,
        'ivy': ivy,
        'hydration': hydration,
        'supportedApis': supportedApis?.toJson(),
      };
}

class CdElementData {
  const CdElementData(this.element, this.lastCdPassDuration, this.cdCount);

  factory CdElementData.fromJson(Json j) =>
      CdElementData(_intList(j['element']), j['lastCdPassDuration'] as num, (j['cdCount'] as num).toInt());

  final ElementPosition element;
  final num lastCdPassDuration;
  final int cdCount;

  Json toJson() => {'element': element, 'lastCdPassDuration': lastCdPassDuration, 'cdCount': cdCount};
}

/// `DevtoolsConfig` keys.
abstract final class DevtoolsConfigKeys {
  static const performanceTrack = 'performanceTrack';
  static const hydrationOverlays = 'hydrationOverlays';
  static const cdHighlighting = 'cdHighlighting';
  static const cdDataStream = 'cdDataStream';
  static const forBlocks = 'forBlocks';
  static const deferBlocks = 'deferBlocks';

  static const all = [performanceTrack, hydrationOverlays, cdHighlighting, cdDataStream, forBlocks, deferBlocks];
}
