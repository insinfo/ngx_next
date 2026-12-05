import 'package:ngx_devtools/src/panel/devtools_client.dart';
import 'package:ngx_next/devtools_protocol.dart';
import 'package:test/test.dart';

Descriptor d(PropType type, String preview, {bool expandable = false, bool editable = false, Object? value}) =>
    Descriptor(
        type: type,
        preview: preview,
        expandable: expandable,
        editable: editable,
        value: value,
        hasValue: value != null);

void main() {
  late InMemoryMessageBus panel;
  late InMemoryMessageBus backend;
  late DevToolsClient client;

  setUp(() {
    (panel, backend) = InMemoryMessageBus.pair(sync: true);
    client = DevToolsClient(panel, inspectedTabId: 7);
  });

  List<String> sentTopics() => [for (final (t, _) in panel.sent) t];

  final forest = [
    DevToolsNode(tagName: 'app-root', component: const ComponentType(name: 'App', isElement: false, id: 0), children: [
      DevToolsNode(
          tagName: 'div', directives: const [DirectiveType(name: 'Tooltip', id: 2)], children: [], hasNativeElement: true),
      DevToolsNode(
          tagName: 'x-item',
          component: const ComponentType(name: 'Item', isElement: false, id: 1),
          children: [],
          changeDetection: ChangeDetection.onPush),
    ]),
  ];

  test('first content script connection enables its frame, then queries availability', () {
    backend.emit(Topic.contentScriptConnected, [0, 'page', 'https://app/#/x']);
    expect(panel.sent.single.$1, Topic.enableFrameConnection);
    expect(panel.sent.single.$2, [0, 7]);
    expect(client.frames()[0]!.url, 'https://app/');
    backend.emit(Topic.frameConnected, [0]);
    expect(client.selectedFrameId(), 0);
    expect(sentTopics().last, Topic.queryNgAvailability);
    backend.emit(Topic.ngAvailability, [
      const NgAvailability(version: '0.1.0', devMode: true, ivy: true, hydration: false, supportedApis: SupportedApis())
          .toJson()
    ]);
    expect(client.availability()!.version, '0.1.0');
    expect(sentTopics().last, Topic.getLatestComponentExplorerView);
  });

  test('forest rows, collapse and selection', () {
    backend.emit(Topic.latestComponentExplorerView, [ComponentExplorerView(forest).toJson()]);
    expect([for (final r in client.treeRows()) r.label], ['App', 'div', 'Item']);
    expect(client.treeRows()[1].directiveNames, ['Tooltip']);
    client.toggleCollapsed(client.treeRows().first);
    expect(client.treeRows().length, 1);
    client.toggleCollapsed(client.treeRows().first);

    client.selectNode([0, 1]);
    expect(sentTopics().sublist(sentTopics().length - 2), [Topic.setSelectedComponent, Topic.getLatestComponentExplorerView]);
    final query = ComponentExplorerViewQuery.fromJson((panel.sent.last.$2.single as Map).cast());
    expect(query.selectedElement, [0, 1]);
    expect(client.selectedNode()!.component!.name, 'Item');
  });

  test('properties, nested expansion and editing', () {
    backend.emit(Topic.latestComponentExplorerView, [ComponentExplorerView(forest).toJson()]);
    client.selectNode([0, 1]);
    backend.emit(Topic.latestComponentExplorerView, [
      ComponentExplorerView(forest, {
        'Item': Properties(props: {
          'count': d(PropType.number, '1', editable: true, value: 1),
          'user': d(PropType.object, 'User {...}', expandable: true),
        }),
      }).toJson()
    ]);
    expect([for (final r in client.propertyRows()) r.name], ['count', 'user']);
    final user = client.propertyRows()[1];
    expect(user.directiveIndex, isNull);

    client.toggleProperty(user);
    expect(panel.sent.last.$1, Topic.getNestedProperties);
    expect(panel.sent.last.$2, [
      {'element': [0, 1]},
      ['user']
    ]);
    backend.emit(Topic.nestedProperties, [
      const DirectivePosition([0, 1]).toJson(),
      Properties(props: {'name': d(PropType.string, '"Ann"', editable: true, value: 'Ann')}).toJson(),
      ['user'],
    ]);
    expect([for (final r in client.propertyRows()) r.path.join('.')], ['count', 'user', 'user.name']);

    client.updateProperty(client.propertyRows().first, parseEditedValue('5', PropType.number));
    final update = UpdatedStateData.fromJson((panel.sent[panel.sent.length - 2].$2.single as Map).cast());
    expect(update.keyPath, ['count']);
    expect(update.newValue, 5);
    expect(update.directiveId.element, [0, 1]);
  });

  test('inspector selectComponent selects the node by id', () {
    backend.emit(Topic.latestComponentExplorerView, [ComponentExplorerView(forest).toJson()]);
    client.setInspecting(true);
    expect(sentTopics().last, Topic.inspectorStart);
    backend.emit(Topic.selectComponent, [2]);
    expect(client.selectedPosition(), [0, 0]);
    expect(client.inspecting(), isFalse);
    expect(sentTopics(), contains(Topic.inspectorEnd));
  });

  test('profiler frames and rows', () {
    client.startProfiling();
    expect(sentTopics().last, Topic.startProfiling);
    final frame = ProfilerFrame(source: 'click', duration: 3, directives: [
      ElementProfile(directives: [
        DirectiveProfile(name: 'App', isElement: false, isComponent: true, changeDetection: 1, lifecycle: {'ngDoCheck': 0.5})
      ], children: [
        null,
        ElementProfile(directives: [
          DirectiveProfile(name: 'Item', isElement: false, isComponent: true, outputs: {'changed': 2})
        ]),
      ]),
    ]);
    backend.emit(Topic.sendProfilerChunk, [frame.toJson()]);
    client.stopProfiling();
    backend.emit(Topic.profilerResults, [ProfilerFrame(source: '', duration: 0).toJson()]);
    expect(client.recording(), isFalse);
    expect(client.profilerFrames().length, 2);
    client.selectedFrameIndex.set(0);
    final rows = client.profileRows();
    expect([for (final r in rows) '${r.name}@${r.depth}=${r.total}'], ['App@0=1.5', 'Item@1=2']);
  });

  test('routes, injector providers and transfer state', () {
    backend.emit(Topic.updateRouterTree, [
      [
        Route(path: 'App Root', component: 'App Root', isActive: true, isAux: false, isLazy: false, children: [
          Route(path: '/home', component: 'Home', isActive: true, isAux: false, isLazy: false),
        ]).toJson()
      ]
    ]);
    expect([for (final r in client.routeRows()) '${r.depth}:${r.route.path}'], ['0:App Root', '1:/home']);
    client.navigate('/home');
    expect(panel.sent.last.$2, ['/home']);

    const inj = SerializedInjector(id: '3', name: 'Root', type: 'environment', providers: 1);
    client.selectInjector(inj);
    expect(panel.sent.last.$1, Topic.getInjectorProviders);
    backend.emit(Topic.latestInjectorProviders, [
      inj.toJson(),
      [const SerializedProviderRecord(token: 'Svc', type: 'type', multi: false, isViewProvider: false, index: 0).toJson()]
    ]);
    expect(client.providers().single.token, 'Svc');

    backend.emit(Topic.transferStateData, [
      {'k': 1}
    ]);
    expect(client.transferState(), {'k': 1});
  });

  test('parseEditedValue', () {
    expect(parseEditedValue('12.5', PropType.number), 12.5);
    expect(parseEditedValue('true', PropType.boolean), true);
    expect(parseEditedValue(' x ', PropType.string), ' x ');
    expect(parseEditedValue('null', PropType.nullType), isNull);
    expect(parseEditedValue('"a"', PropType.undefined), 'a');
  });
}
