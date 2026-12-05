import 'dart:async';
import 'dart:convert';

import 'package:ngx_next/devtools_protocol.dart';
import 'package:test/test.dart';

/// Encodes to JSON text and back, like the wire.
Json wire(Json j) => (jsonDecode(jsonEncode(j)) as Map).cast<String, Object?>();

void main() {
  group('serialization matches Angular DevTools shapes', () {
    test('Descriptor', () {
      final d = Descriptor(
          expandable: false, editable: true, type: PropType.string, preview: '"a"', value: 'a', hasValue: true);
      expect(wire(d.toJson()), {
        'expandable': false,
        'value': 'a',
        'editable': true,
        'type': 1,
        'preview': '"a"',
        'containerType': null,
      });
      final noValue = Descriptor(expandable: true, editable: false, type: PropType.object, preview: '{...}');
      expect(noValue.toJson().containsKey('value'), isFalse);
      final back = Descriptor.fromJson(wire(d.toJson()));
      expect((back.type, back.preview, back.value, back.hasValue), (PropType.string, '"a"', 'a', true));
    });

    test('PropType indexes', () {
      expect(PropType.number.index, 0);
      expect(PropType.htmlNode.index, 5);
      expect(PropType.object.index, 9);
      expect(PropType.map.index, 13);
      expect(PropType.error.index, 15);
    });

    test('nested descriptors', () {
      final d = Descriptor(
        expandable: true,
        editable: false,
        type: PropType.array,
        preview: 'Array(1)',
        hasValue: true,
        value: [Descriptor(expandable: false, editable: true, type: PropType.number, preview: '1', value: 1, hasValue: true)],
      );
      final back = Descriptor.fromJson(wire(d.toJson()));
      expect((back.nested! as List<Descriptor>).single.value, 1);
    });

    test('DevToolsNode and ComponentExplorerView', () {
      final view = ComponentExplorerView([
        DevToolsNode(
          tagName: 'app-root',
          component: const ComponentType(name: 'App', isElement: false, id: 0),
          directives: const [DirectiveType(name: 'Tip', id: 1)],
          children: [DevToolsNode(tagName: 'p', hasNativeElement: true)],
          changeDetection: ChangeDetection.onPush,
          hasNativeElement: true,
          resolutionPath: const [SerializedInjector(id: '0', name: 'App', type: 'element', providers: 2)],
        )
      ], {
        'App': Properties(props: {}, metadata: {'framework': Framework.angular, 'name': 'App'}),
      });
      final j = wire(view.toJson());
      final node = (j['forest']! as List).single as Map;
      expect(node['tagName'], 'app-root');
      expect(node['static'], false);
      expect(node['controlFlowBlock'], isNull);
      expect(node.containsKey('controlFlowBlock'), isTrue);
      expect(node['changeDetection'], 'ng-on-push');
      expect((node['component'] as Map)['id'], 0);
      final back = ComponentExplorerView.fromJson(j);
      expect(back.forest.single.children.single.tagName, 'p');
      expect(back.forest.single.resolutionPath!.single.providers, 2);
      expect(back.properties!['App']!.metadata!['name'], 'App');
    });

    test('ProfilerFrame keeps sparse positions', () {
      final frame = ProfilerFrame(source: '', duration: 1.5, directives: [
        null,
        ElementProfile(directives: [
          DirectiveProfile(name: 'App', isElement: false, isComponent: true, changeDetection: 0.5, lifecycle: {'ngOnInit': 0.1})
        ]),
      ]);
      final j = wire(frame.toJson());
      expect((j['directives'] as List).first, isNull);
      final back = ProfilerFrame.fromJson(j);
      expect(back.directives[1]!.directives.single.lifecycle['ngOnInit'], 0.1);
      expect(back.directives[1]!.type, 'element');
    });

    test('queries and positions', () {
      const q = ComponentExplorerViewQuery(
          [0, 1],
          PropertyQuery.specified({
            'App': [NestedProp('items', [NestedProp(0, [])])]
          }));
      final j = wire(q.toJson());
      expect(j['propertyQuery'], {
        'type': 1,
        'properties': {
          'App': [
            {
              'name': 'items',
              'children': [
                {'name': 0, 'children': <Object?>[]}
              ]
            }
          ]
        }
      });
      final back = ComponentExplorerViewQuery.fromJson(j);
      expect(back.propertyQuery.properties['App']!.single.children.single.name, 0);
      expect(wire(const PropertyQuery.all().toJson()), {'type': 0});
      expect(wire(const DirectivePosition([0], 2).toJson()), {'element': [0], 'directive': 2});
      expect(wire(const DirectivePosition([0]).toJson()), {'element': [0]});
    });

    test('Route, SerializedProviderRecord, availability, signal graph', () {
      final route = Route(path: '/a', component: 'A', isActive: true, isAux: false, isLazy: false, title: 'T');
      expect(Route.fromJson(wire(route.toJson())).title, 'T');
      final multi = SerializedProviderRecord(token: 'T', type: 'multi', multi: true, isViewProvider: false, index: [1, 2]);
      expect(SerializedProviderRecord.fromJson(wire(multi.toJson())).index, [1, 2]);
      final a = NgAvailability(version: '1', devMode: true, ivy: true, hydration: false, supportedApis: const SupportedApis(routes: true));
      expect(NgAvailability.fromJson(wire(a.toJson())).supportedApis!.routes, isTrue);
      const detection = AngularDetection(isIvy: true, isAngular: true, isDebugMode: true, isSupportedAngularVersion: true);
      expect(detection.toJson()['isAngularDevTools'], isTrue);
      final graph = DebugSignalGraph([
        DebugSignalGraphNode(
            id: 's1',
            kind: 'signal',
            epoch: 1,
            preview: Descriptor(expandable: false, editable: false, type: PropType.number, preview: '1'),
            debuggable: false)
      ], const [DebugSignalGraphEdge(0, 0)]);
      final back = DebugSignalGraph.fromJson(wire(graph.toJson()));
      expect(back.nodes.single.id, 's1');
      expect(back.edges.single.producer, 0);
      final pos = SignalNodePosition(locator: [0, 1], signalId: 's1');
      expect(SignalNodePosition.fromJson(wire(pos.toJson())).locator, [0, 1]);
    });

    test('comm uris strip query and fragment', () {
      expect(backendUri('http://x/a?b=1#c'), 'angular-devtools-backend-http://x/a');
      expect(contentScriptUri('http://x/a'), 'angular-devtools-content-script-http://x/a');
      expect(detectAngularScriptUri('http://x/a#f'), 'angular-devtools-detect-angular-http://x/a');
    });
  });

  group('buses', () {
    test('InMemoryMessageBus delivers to the peer asynchronously', () async {
      final (a, b) = InMemoryMessageBus.pair();
      final got = <List<Object?>>[];
      b.on('x', got.add);
      a.emit('x', [1, 'two']);
      expect(got, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(got, [
        [1, 'two']
      ]);
      var onceCount = 0;
      b.once('y', (_) => onceCount++);
      a
        ..emit('y')
        ..emit('y');
      await Future<void>.delayed(Duration.zero);
      expect(onceCount, 1);
      a.destroy();
      expect(a.emit('x'), isFalse);
    });

    test('PriorityAwareMessageBus throttles and blocks tree requests', () {
      final (a, b) = InMemoryMessageBus.pair(sync: true);
      final timers = <void Function()>[];
      final bus = PriorityAwareMessageBus(a, setTimeout: (d, cb) {
        timers.add(cb);
        return Timer(const Duration(days: 1), () {});
      });
      final seen = <String>[];
      b.onAny((t, _) => seen.add(t));
      expect(bus.emit(Topic.getLatestComponentExplorerView), isTrue);
      expect(bus.emit(Topic.getLatestComponentExplorerView), isFalse, reason: 'throttled');
      timers.removeAt(0)();
      expect(bus.emit(Topic.getNestedProperties, [{}, []]), isTrue);
      expect(bus.emit(Topic.getLatestComponentExplorerView), isFalse, reason: 'nested properties in flight');
      // The response unblocks tree requests.
      bus.on(Topic.nestedProperties, (_) {});
      b.emit(Topic.nestedProperties, [{}, {}, []]);
      expect(bus.emit(Topic.getLatestComponentExplorerView), isTrue);
      expect(seen, [Topic.getLatestComponentExplorerView, Topic.getNestedProperties, Topic.getLatestComponentExplorerView]);
    });
  });
}
