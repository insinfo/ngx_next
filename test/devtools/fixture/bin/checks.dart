// Runs inside the compiled fixture (see test/devtools/compiled_app_test.dart):
// exercises the dev-mode debug utilities and the DevTools backend against
// components compiled by the ngx compiler, on the server renderer.
import 'dart:async';

import 'package:fixture/app.dart';
import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/devtools.dart';
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/debug/debug.dart' as debug;
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/render.dart';
import 'package:test/test.dart';

late SDocument doc;
late ApplicationRef app;
late ComponentRef<AppRoot> ref;

SElement q(String s) => doc.querySelector(s)!;

void main() {
  setUpAll(() async {
    debug.setupFrameworkInjectorProfiler();
    doc = SDocument();
    doc.body.appendChild(SElement('app-root'));
    app = await bootstrapServerApplication(doc);
    ref = app.bootstrap(AppRootNgDef);
    await app.whenStable();
  });

  group('discovery utils', () {
    test('getComponent / getDirectives', () {
      expect(debug.getComponent(q('app-root')), same(ref.instance));
      expect(debug.getComponent(q('h1')), isNull);
      final dirs = debug.getDirectives(q('h1'));
      expect(dirs.single, isA<Tip>());
      // Components are not directives (Angular semantics).
      expect(debug.getDirectives(q('app-root')), isEmpty);
      expect(debug.getComponent(doc.querySelectorAll('x-item').first), isA<Item>());
    });

    test('getOwningComponent / getContext / getHostElement / getRootComponents', () {
      final tip = debug.getDirectives(q('h1')).single;
      expect(debug.getOwningComponent(tip), same(ref.instance));
      expect(debug.getOwningComponent(q('h1')), same(ref.instance));
      final items = doc.querySelectorAll('x-item');
      final projected = debug.getComponent(items[0])! as Item;
      final conditional = debug.getComponent(items[1])! as Item;
      expect(projected.label(), 'projected');
      expect(conditional.label(), 'cond');
      // Projected content belongs to the component that declares it.
      expect(debug.getOwningComponent(projected), same(ref.instance));
      expect(debug.getOwningComponent(items[0]), same(ref.instance));
      expect(debug.getOwningComponent(conditional), same(ref.instance));
      // Nodes of a component's template: context is the component.
      expect(debug.getContext(items[0].querySelector('span')!), same(projected));
      expect(debug.getContext(q('h1')), same(ref.instance));
      expect(debug.getHostElement(projected), same(items[0]));
      expect(debug.getRootComponents(projected), [same(ref.instance)]);
      expect(debug.getRootComponents(q('h1')), [same(ref.instance)]);
    });

    test('getListeners', () {
      final button = debug.getListeners(q('button'));
      expect(button.map((l) => (l.name, l.type)), [('click', 'dom')]);
      final item = debug.getListeners(doc.querySelectorAll('x-item').first);
      expect(item.map((l) => (l.name, l.type)), [('picked', 'output')]);
    });

    test('applyChanges', () {
      ref.instance.title = 'Changed';
      debug.applyChanges(ref.instance);
      expect(q('h1').textContent, 'Changed');
      ref.instance.title = 'Devtools';
      debug.applyChanges(ref.instance);
    });

    test('getInjector / resolution path / providers / dependencies', () {
      final itemEl = doc.querySelectorAll('x-item').first;
      final injector = debug.getInjector(itemEl);
      expect(injector, isA<NodeInjector>());
      final path = debug.getInjectorResolutionPath(injector);
      expect(path.first, same(injector));
      expect(path.last, same(Injector.nullInjector));
      expect(path.whereType<EnvironmentInjector>(), isNotEmpty);
      final deps = debug.getDependenciesFromInjectable(injector, Item)!;
      final logger = deps.dependencies.singleWhere((d) => d.token == Logger);
      expect(logger.providedIn, isA<EnvironmentInjector>());
      final env = logger.providedIn!;
      expect(debug.getInjectorProviders(env).map((r) => r.token), contains(Logger));
      expect(debug.getInjectorMetadata(injector)!.type, 'element');
      expect(debug.getInjectorMetadata(env)!.type, 'environment');
    });

    test('directive metadata and compiler debug info', () {
      final item = debug.getComponent(doc.querySelectorAll('x-item').first)!;
      final meta = debug.getDirectiveMetadata(item)!;
      expect(meta.name, 'Item');
      expect(meta.inputs, {'label': 'label'});
      expect(meta.outputs, {'picked': 'picked'});
      expect(meta.debugInfo!.filePath, 'package:fixture/app.dart');
      final names = debug.debugPropertiesOf(ref.instance)!.map((p) => p.name).toList();
      expect(names, containsAll(['title', 'count', 'show', 'tags', 'meta', 'picked', 'doubled', 'twice']));
      expect(names, isNot(contains('_secret')));
      final title = debug.debugPropertiesOf(ref.instance)!.firstWhere((p) => p.name == 'title');
      expect(title.isWritable, isTrue);
      final twice = debug.debugPropertiesOf(ref.instance)!.firstWhere((p) => p.name == 'twice');
      expect(twice.isGetter, isTrue);
      expect(twice.isWritable, isFalse);
    });

    test('signal graph', () {
      final graph = debug.getSignalGraph(debug.getInjector(q('app-root')));
      final template = graph.nodes.where((n) => n.kind.name == 'template').single;
      expect(template.label, 'app-root');
      expect(template.debuggableFn, same(ref.instance));
      expect(graph.nodes.map((n) => n.kind.name), contains('signal'));
      expect(graph.edges, isNotEmpty);
    });
  });

  group('profiler', () {
    test('change detection and output events in order', () async {
      final events = <String>[];
      final remove = debug.setProfiler((e, instance, fn) {
        final who = instance == null ? '' : '(${debug.debugClassNameOf(instance)}${fn is String ? '.$fn' : ''})';
        events.add('${e.name}$who');
      });
      final projected = debug.getComponent(doc.querySelectorAll('x-item').first)! as Item;
      projected.pick();
      await app.whenStable();
      remove();
      expect(ref.instance.picked, ['projected']);
      final interesting = events
          .where((e) => !e.startsWith('lifecycle') && !e.startsWith('hostBindings') && !e.startsWith('afterRender'))
          .toList();
      expect(interesting.first, 'outputStart(AppRoot.picked)');
      expect(interesting[1], 'outputEnd(AppRoot.picked)');
      final cd = interesting.indexOf('changeDetectionStart');
      expect(cd, greaterThan(1));
      expect(interesting.sublist(cd), containsAllInOrder(['changeDetectionStart', 'changeDetectionSyncStart',
          'templateUpdateStart(AppRoot)', 'templateUpdateEnd(AppRoot)', 'changeDetectionSyncEnd', 'changeDetectionEnd']));
    });
  });

  group('backend', () {
    late InMemoryMessageBus ui;
    late DevToolsBackend backend;
    final received = <(String, List<Object?>)>[];

    setUpAll(() {
      final (pageEnd, uiEnd) = InMemoryMessageBus.pair(sync: true);
      ui = uiEnd;
      ui.onAny((t, a) => received.add((t, a)));
      backend = DevToolsBackend(pageEnd, treeDirtyDebounce: Duration.zero);
    });

    List<Object?> last(String topic) => received.lastWhere((m) => m.$1 == topic).$2;

    test('ngAvailability', () {
      ui.emit(Topic.queryNgAvailability);
      final a = NgAvailability.fromJson((last(Topic.ngAvailability)[0] as Map).cast());
      expect(a.devMode, isTrue);
      expect(a.supportedApis!.dependencyInjection, isTrue);
    });

    test('component explorer view', () {
      ui.emit(Topic.getLatestComponentExplorerView);
      final view = ComponentExplorerView.fromJson((last(Topic.latestComponentExplorerView)[0] as Map).cast());
      final root = view.forest.single;
      expect(root.component!.name, 'AppRoot');
      expect(root.changeDetection, ChangeDetection.eager);
      expect(root.resolutionPath!.first.type, 'element');
      // The button has a listener but no directive: not displayed.
      expect(root.children.map((c) => c.tagName), ['h1', 'x-panel', 'x-item', 'i', 'i']);
      expect(root.children[0].directives!.single.name, 'Tip');
      expect(root.children[1].children.single.component!.name, 'Item');
    });

    test('control flow blocks', () {
      DevToolsNode root() {
        ui.emit(Topic.getLatestComponentExplorerView);
        return ComponentExplorerView.fromJson((last(Topic.latestComponentExplorerView)[0] as Map).cast()).forest.single;
      }

      final config = getConfig();
      config.set({DevtoolsConfigKeys.forBlocks: true, DevtoolsConfigKeys.deferBlocks: true});
      addTearDown(() {
        config.set({DevtoolsConfigKeys.forBlocks: false, DevtoolsConfigKeys.deferBlocks: false});
        root();
      });
      final nodes = root().children;
      expect(nodes.map((c) => c.tagName), ['h1', 'x-panel', 'x-item', '@for', '@defer']);
      final loop = nodes[3];
      expect(loop.children.map((c) => c.tagName), ['i', 'i']);
      expect(loop.controlFlowBlock, containsPair('type', 1));
      expect(loop.controlFlowBlock, containsPair('trackExpression', 'item'));
      expect(loop.controlFlowBlock!['items'], hasLength(2));
      final defer = nodes[4];
      expect(defer.children.single.tagName, '<html_content>');
      expect(defer.children.single.isStatic, isTrue);
      expect(defer.controlFlowBlock, containsPair('state', 'placeholder'));
      expect(defer.controlFlowBlock, containsPair('renderedBlock', 'placeholder'));
      expect(defer.controlFlowBlock!['triggers'], {
        'defer': ['when <expression>'],
        'hydrate': <String>[],
        'prefetch': <String>[],
      });

      config.set({DevtoolsConfigKeys.deferBlocks: false});
      expect(root().children.map((c) => c.tagName), ['h1', 'x-panel', 'x-item', '@for']);
    });

    test('properties of the selected component', () {
      ui.emit(Topic.getLatestComponentExplorerView, [
        const ComponentExplorerViewQuery([0], PropertyQuery.all()).toJson()
      ]);
      final view = ComponentExplorerView.fromJson((last(Topic.latestComponentExplorerView)[0] as Map).cast());
      final props = view.properties!['AppRoot']!.props;
      expect(props['title']!.preview, '"Devtools"');
      expect(props['title']!.editable, isTrue);
      expect(props['title']!.value, 'Devtools');
      expect(props['count']!.containerType, ContainerType.writableSignal);
      expect(props['count']!.preview, 'Signal(0)');
      expect(props['count']!.editable, isTrue);
      expect(props['doubled']!.containerType, ContainerType.readonlySignal);
      expect(props['doubled']!.editable, isFalse);
      expect(props['twice']!.preview, '(...)');
      expect(props['twice']!.editable, isFalse);
      expect(props['tags']!.type, PropType.array);
      expect(props['tags']!.expandable, isTrue);
      expect(props['tags']!.hasValue, isFalse, reason: 'level 0: children are fetched lazily');
      expect(props['meta']!.type, PropType.object);
      expect(props.containsKey('_secret'), isFalse);
      final metadata = view.properties!['AppRoot']!.metadata!;
      expect(metadata['framework'], 'angular');
      expect(metadata['changeDetection'], 1);
    });

    test('nested properties', () {
      ui.emit(Topic.getNestedProperties, [const DirectivePosition([0]).toJson(), ['meta']]);
      final args = last(Topic.nestedProperties);
      final props = Properties.fromJson((args[1] as Map).cast()).props;
      expect(props['k']!.value, 1);
      expect(props['nested']!.type, PropType.object);
      expect(props['nested']!.expandable, isTrue);
      expect(args[2], ['meta']);
    });

    test('selected property queries serialize the expanded level', () {
      ui.emit(Topic.getLatestComponentExplorerView, [
        const ComponentExplorerViewQuery([0], PropertyQuery.specified({
          'AppRoot': [NestedProp('meta', [NestedProp('nested', [])])]
        })).toJson()
      ]);
      final view = ComponentExplorerView.fromJson((last(Topic.latestComponentExplorerView)[0] as Map).cast());
      final meta = view.properties!['AppRoot']!.props['meta']!;
      final children = meta.nested! as Map<String, Descriptor>;
      expect(children['k']!.value, 1);
      // One level below the selected property; deeper levels only for
      // nodes the UI lists as expanded (Angular's MAX_LEVEL).
      expect(children['nested']!.expandable, isTrue);
      expect(children['nested']!.hasValue, isFalse);
    });

    test('updateState edits fields, signals and nested values', () async {
      ui.emit(Topic.updateState, [UpdatedStateData(const DirectivePosition([0]), ['title'], 'Edited').toJson()]);
      expect(ref.instance.title, 'Edited');
      expect(q('h1').textContent, 'Edited');
      ui.emit(Topic.updateState, [UpdatedStateData(const DirectivePosition([0]), ['count'], 5).toJson()]);
      expect(ref.instance.count(), 5);
      await app.whenStable();
      expect(q('button').textContent, '5');
      ui.emit(Topic.updateState, [UpdatedStateData(const DirectivePosition([0]), ['meta', 'k'], 2).toJson()]);
      expect(ref.instance.meta['k'], 2);
      ui.emit(Topic.updateState, [UpdatedStateData(const DirectivePosition([0, 0], 0), ['shown'], 3).toJson()]);
      expect((debug.getDirectives(q('h1')).single as Tip).shown, 3);
    });

    test('profiler frames', () async {
      ui.emit(Topic.getLatestComponentExplorerView);
      ui.emit(Topic.startProfiling);
      ref.instance.count.set(42);
      await app.whenStable();
      await Future<void>.delayed(Duration.zero);
      final chunk = ProfilerFrame.fromJson((last(Topic.sendProfilerChunk)[0] as Map).cast());
      final rootProfile = chunk.directives[0]!;
      final appProfile = rootProfile.directives.firstWhere((d) => d.name == 'AppRoot');
      expect(appProfile.isComponent, isTrue);
      expect(appProfile.changeDetection, isNotNull);
      ui.emit(Topic.stopProfiling);
      expect(received.where((m) => m.$1 == Topic.profilerResults), isNotEmpty);
    });

    test('component tree dirty after change detection', () async {
      received.clear();
      ref.instance.count.set(43);
      await app.whenStable();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(received.map((m) => m.$1), contains(Topic.componentTreeDirty));
    });

    test('injector providers', () {
      ui.emit(Topic.getLatestComponentExplorerView);
      final view = ComponentExplorerView.fromJson((last(Topic.latestComponentExplorerView)[0] as Map).cast());
      final itemNode = view.forest.single.children[1].children.single;
      final env = itemNode.resolutionPath!.firstWhere((i) => i.type == 'environment');
      ui.emit(Topic.getInjectorProviders, [env.toJson()]);
      final args = last(Topic.latestInjectorProviders);
      final records = [for (final r in args[1] as List) SerializedProviderRecord.fromJson((r as Map).cast())];
      expect(records.map((r) => r.token), contains('Logger'));
      final element = itemNode.resolutionPath!.first;
      expect(element.name, 'Item');
      ui.emit(Topic.getInjectorProviders, [element.toJson()]);
      final elementRecords = last(Topic.latestInjectorProviders)[1] as List;
      // Like Angular: providers configured on the element plus the special
      // framework tokens (directive classes are not listed).
      expect(elementRecords.map((r) => (r as Map)['token']), containsAll(['ElementRef', 'Injector']));
      expect(elementRecords.map((r) => (r as Map)['type']), everyElement('internal'));
    });

    test('signal graph', () {
      ui.emit(Topic.getSignalGraph, [[0]]);
      final graph = DebugSignalGraph.fromJson((last(Topic.latestSignalGraph)[0] as Map).cast());
      expect(graph.nodes.map((n) => n.kind), containsAll(['template', 'signal']));
      final template = graph.nodes.firstWhere((n) => n.kind == 'template');
      expect(template.debuggable, isTrue);
    });

    test('transfer state and routes', () {
      ui.emit(Topic.getTransferState);
      expect(last(Topic.transferStateData)[0], isA<Map<Object?, Object?>>());
      ui.emit(Topic.getRoutes);
      expect(received.where((m) => m.$1 == Topic.updateRouterTree), isEmpty, reason: 'no router provided');
    });

    test('shutdown', () {
      expect(backend.manager.getIndexedDirectiveForest(), isNotEmpty);
      ui.emit(Topic.shutdown);
      expect(debug.profilerEnabled, isFalse);
      unawaited(Future<void>.value());
    });
  });
}
