import 'package:ngx_next/src/core/debug/debug.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/render/renderer.dart' show DomEvent;
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_debug_node.dart';
import 'package:test/test.dart';

import 'debug_test_support.dart';

void main() {
  setUpAll(setupFrameworkInjectorProfiler);

  test('server renderer provides the debug node adapter', () async {
    final (app, _) = await bootHello();
    app.bootstrap(helloDef);
    expect(debugNodeAdapter, same(ServerDebugNodeAdapter.instance));
  });

  test('component, context, owning component, host element, roots', () async {
    final (app, doc) = await bootHello();
    final ref = app.bootstrap(helloDef);
    await app.whenStable();
    final host = doc.querySelector('x-hello')!;
    final p = doc.querySelector('p')!;
    final span = doc.querySelector('span')!;
    final text = p.children.single;

    expect(getComponent(host), same(ref.instance));
    expect(getComponent(p), isNull);
    expect(getContext(p), same(ref.instance));
    expect(getContext(text), same(ref.instance));
    expect(getOwningComponent(p), same(ref.instance));
    expect(getOwningComponent(span), same(ref.instance), reason: 'embedded @if view root');
    expect(getOwningComponent(ref.instance), isNull, reason: 'root component has no owner');
    expect(getHostElement(ref.instance), same(host));
    expect(getRootComponents(span), [same(ref.instance)]);
    expect(getDirectives(host), isEmpty);
    expect(getDirectives(text), isEmpty);
  });

  test('listeners', () async {
    final (app, doc) = await bootHello();
    final ref = app.bootstrap(helloDef);
    await app.whenStable();
    final button = doc.querySelector('button')!;
    final listeners = getListeners(button);
    expect(listeners, hasLength(1));
    expect(listeners.single.name, 'click');
    expect(listeners.single.type, 'dom');
    expect(listeners.single.element, same(button));
    expect(getListeners(doc.querySelector('p')!), isEmpty);
    // Calling the recorded callback runs the handler like an event would.
    listeners.single.callback(_FakeEvent());
    await app.whenStable();
    expect(ref.instance.count(), 1);
    expect(button.textContent, '1');
  });

  test('applyChanges refreshes the component', () async {
    final (app, doc) = await bootHello();
    final ref = app.bootstrap(helloDef);
    await app.whenStable();
    ref.instance.name = 'debug';
    applyChanges(ref.instance);
    expect(doc.querySelector('p')!.textContent, 'Hello debug');
  });

  test('injector discovery', () async {
    final (app, doc) = await bootHello();
    final ref = app.bootstrap(helloDef);
    await app.whenStable();
    final host = doc.querySelector('x-hello')!;
    final injector = getInjector(host);
    expect(injector, isA<NodeInjector>());
    expect(getInjector(ref.instance), same(injector));
    expect(getInjector(doc.querySelector('p')!), same(injector), reason: 'nearest element injector');
    final path = getInjectorResolutionPath(injector);
    expect(path.first, same(injector));
    expect(path[1], same(app.injector));
    expect(path.last, same(Injector.nullInjector));
    expect(getInjectorMetadata(injector)!.type, 'element');
    expect(getInjectorMetadata(injector)!.source, same(host));
    expect(getInjectorMetadata(app.injector)!.type, 'environment');
    expect(getInjectorMetadata(Injector.nullInjector)!.type, 'null');

    final providers = getInjectorProviders(app.injector).map((r) => r.token);
    expect(providers, contains(Greeter));
    final nodeProviders = getInjectorProviders(injector).map((r) => r.token);
    expect(nodeProviders, containsAll(specialProviderTokens));

    final deps = getDependenciesFromInjectable(injector, HelloComponent)!;
    expect(deps.instance, same(ref.instance));
    final greeter = deps.dependencies.single;
    expect(greeter.token, Greeter);
    expect(greeter.value, isA<Greeter>());
    expect(greeter.providedIn, same(app.injector));
  });

  test('directive metadata and class debug info', () async {
    final (app, _) = await bootHello();
    final ref = app.bootstrap(helloDef);
    final meta = getDirectiveMetadata(ref.instance)!;
    expect(meta.name, 'HelloComponent');
    expect(meta.isComponent, isTrue);
    expect(meta.inputs, {'name': 'name'});
    expect(debugClassNameOf(ref.instance), 'HelloComponent');
    expect(debugPropertiesOf(ref.instance)!.map((p) => p.name), ['name', 'count', 'show', 'log']);
    expect(getDirectiveMetadata(Object()), isNull);
  });

  test('signal graph and watch', () async {
    final (app, _) = await bootHello();
    final ref = app.bootstrap(helloDef);
    await app.whenStable();
    final graph = getSignalGraph(getInjector(ref.instance));
    final template = graph.nodes.singleWhere((n) => n.kind.name == 'template');
    expect(template.label, 'x-hello');
    final signals = graph.nodes.where((n) => n.kind.name == 'signal').toList();
    expect(signals.map((n) => n.value), containsAll([0, true]));
    expect(graph.edges.every((e) => graph.nodes[e.consumer] == template), isTrue);
    final countNode = signals.firstWhere((n) => n.value == 0);
    final logs = <String>[];
    toggleWatchSignal(countNode.id, log: logs.add);
    ref.instance.count.set(7);
    await Future<void>.delayed(Duration.zero);
    expect(logs.join(), contains('7'));
    toggleWatchSignal(countNode.id, log: logs.add);
    final transitive = getSignalTransitiveDependencies([template.id]);
    expect(transitive.nodes.map((n) => n.id), contains(countNode.id));
  });

  test('non-node arguments', () {
    expect(getComponent(SText('x')), isNull);
    expect(getListeners(SElement('div')), isEmpty);
    expect(getInjector(SElement('div')), same(Injector.nullInjector));
  });
}

class _FakeEvent implements DomEvent {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
