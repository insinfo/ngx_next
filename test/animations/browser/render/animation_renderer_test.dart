// Port of the engine-hook specs of
// angular/packages/platform-browser/animations/test/animation_renderer_spec.ts
// (`AnimationRenderer`, `AnimationRendererFactory`), plus the async
// renderer's delegation (async_animation_renderer_spec.ts), on the server DOM.
import 'dart:async';

import 'package:ngx_next/animations.dart' hide group;
import 'package:ngx_next/animations_browser.dart';
import 'package:ngx_next/animations_testing.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

class MockAnimationEngine extends AnimationEngine {
  MockAnimationEngine(Object doc) : super(doc, MockAnimationDriver(), NoopAnimationStyleNormalizer());

  final Map<String, List<List<Object?>>> captures = {};
  final List<AnimationTriggerMetadata> triggers = [];
  int flushes = 0;

  void _capture(String name, List<Object?> args) => (captures[name] ??= []).add(args);

  @override
  void registerTrigger(
      String componentId, String namespaceId, Object hostElement, String name, AnimationTriggerMetadata metadata) {
    triggers.add(metadata);
  }

  @override
  void onInsert(String namespaceId, Object element, Object? parent, bool insertBefore) =>
      _capture('onInsert', [element]);

  @override
  void onRemove(String namespaceId, Object element, Object? context) => _capture('onRemove', [element]);

  @override
  void process(String namespaceId, Object? element, String property, Object? value) =>
      _capture('setProperty', [element, property, value]);

  @override
  void Function() listen(String namespaceId, Object element, String eventName, String eventPhase,
      void Function(AnimationEvent? event) callback) {
    _capture('listen', [element, eventName, eventPhase]);
    return () {};
  }

  @override
  void flush([int microtaskId = -1]) => flushes++;

  @override
  void destroy(String namespaceId, Object? context) {}
}

class _Type implements RendererType {
  const _Type([this.animations = const []]);
  @override
  String get id => 'id';
  @override
  ViewEncapsulation get encapsulation => ViewEncapsulation.none;
  @override
  List<String> get styles => const [];
  @override
  List<String>? getExternalStyles([String? encapsulationId]) => null;
  @override
  final List<Object>? animations;
}

void main() {
  late SDocument doc;
  late SElement element;
  late MockAnimationEngine engine;
  late AnimationRendererFactory factory;

  setUp(() {
    doc = SDocument();
    element = SElement('div');
    SElement('div').appendChild(element);
    engine = MockAnimationEngine(doc);
    factory = AnimationRendererFactory(ServerRenderer(doc), engine, NoopNgZone());
  });

  Renderer makeRenderer([List<Object> animationTriggers = const []]) =>
      factory.createRenderer(element, _Type(animationTriggers));

  group('AnimationRenderer', () {
    test("hooks into the engine's insert operations when appending children", () {
      final renderer = makeRenderer();
      renderer.appendChild(SElement('div'), element);
      expect(engine.captures['onInsert']!.removeLast(), [element]);
    });

    test("hooks into the engine's insert operations when inserting a child before another", () {
      final renderer = makeRenderer();
      final container = SElement('div');
      final element2 = SElement('div');
      container.appendChild(element2);
      renderer.insertBefore(container, element, element2);
      expect(engine.captures['onInsert']!.removeLast(), [element]);
    });

    test("hooks into the engine's remove operations when removing children", () {
      final renderer = makeRenderer();
      renderer.removeChild(null, element);
      expect(engine.captures['onRemove']!.removeLast(), [element]);
    });

    test('removes nodes whose animate.leave animations ran right away', () {
      final renderer = makeRenderer();
      final parent = element.parent!;
      renderer.removeChild(parent, element, true);
      expect(engine.captures['onRemove'], isNull);
      expect(element.parent, isNull);
    });

    test("hooks into the engine's setProperty call if the property begins with `@`", () {
      final renderer = makeRenderer();
      renderer.setProperty(element, 'prop', 'value');
      expect(engine.captures['setProperty'], isNull);
      renderer.setProperty(element, '@prop', 'value');
      expect(engine.captures['setProperty']!.removeLast(), [element, 'prop', 'value']);
    });

    test('supports nested animation triggers', () {
      makeRenderer([
        [trigger('myAnimation', [])],
      ]);
      expect(engine.triggers.length, 1);
      expect(engine.triggers[0].name, 'myAnimation');
    });

    test("hooks into the engine's listen call if the event begins with `@`", () {
      final renderer = makeRenderer();
      renderer.listen(element, 'event', (_) {});
      expect(engine.captures['listen'], isNull);
      renderer.listenAnimation(element, '@event.phase', (_) {});
      expect(engine.captures['listen']!.removeLast(), [element, 'event', 'phase']);
    });

    test('resolves the body|document nodes given their values as strings', () {
      final renderer = makeRenderer();
      renderer.listenAnimation('body', '@event', (_) {});
      expect(engine.captures['listen']!.removeLast()[0], same(doc.body));
      renderer.listenAnimation('document', '@event', (_) {});
      expect(engine.captures['listen']!.removeLast()[0], same(doc));
    });

    test('components without animations get a base renderer, shared per delegate', () {
      final a = factory.createRenderer(element, null);
      expect(a, isA<BaseAnimationRenderer>());
      expect(a, isNot(isA<AnimationRenderer>()));
      expect(factory.createRenderer(element, null), same(a));
      // `[@.disabled]` is supported by base renderers.
      expect(() => a.setProperty(element, '@.disabled', true), returnsNormally);
      // Other synthetic properties need the component's triggers.
      expect(() => a.setProperty(element, '@trigger', 'x'), throwsA(isA<Error>().having((e) => e.toString(), 'message', contains('NG05105'))));
    });
  });

  group('AnimationRendererFactory', () {
    test('flushes the engine at the end of the outermost change detection', () {
      final renderer = makeRenderer();
      renderer.begin();
      renderer.begin();
      renderer.end();
      expect(engine.flushes, 0);
      renderer.end();
      expect(engine.flushes, 1);
    });

    test('runs listener callbacks of earlier flushes right away, others in a microtask', () async {
      final log = <Object>[];
      factory.scheduleListenerCallback(0, log.add, 'now');
      expect(log, ['now']);
      factory.scheduleListenerCallback(5, log.add, 'later');
      expect(log, ['now']);
      await Future<void>.delayed(Duration.zero);
      expect(log, ['now', 'later']);
    });
  });

  group('AsyncAnimationRendererFactory', () {
    test('renders without animations until the animation code is loaded, then replays `@` bindings', () async {
      final loaded = Completer<AnimationRendererFactoryLoader>();
      final asyncFactory =
          AsyncAnimationRendererFactory(doc, ServerRenderer(doc), NoopNgZone(), 'noop', moduleImpl: loaded.future);
      final renderer = asyncFactory.createRenderer(element, const _Type()) as DynamicDelegationRenderer;
      // Synthetic properties do not throw while loading; they are replayed.
      renderer.setProperty(element, '@prop', 'value');
      renderer.listenAnimation(element, '@prop.done', (_) {});
      loaded.complete((String type, Object doc, Renderer delegate, NgZone zone) {
        engine = MockAnimationEngine(doc);
        return (factory: AnimationRendererFactory(delegate, engine, zone), flush: engine.flush);
      });
      await Future<void>.delayed(Duration.zero);
      expect(engine.captures['setProperty']!.single, [element, 'prop', 'value']);
      expect(engine.captures['listen']!.single, [element, 'prop', 'done']);
      // Delegates to the animation renderer from now on.
      renderer.setProperty(element, '@prop', 'next');
      expect(engine.captures['setProperty']!.last, [element, 'prop', 'next']);
      // Renderers created after the loading are animation renderers.
      expect(asyncFactory.createRenderer(element, const _Type()), isA<AnimationRenderer>());
    });

    test('falls back to the platform renderer when loading fails', () async {
      final asyncFactory = AsyncAnimationRendererFactory(doc, ServerRenderer(doc), NoopNgZone(), 'noop',
          moduleImpl: Future<AnimationRendererFactoryLoader>.error(StateError('offline')));
      final renderer = asyncFactory.createRenderer(element, const _Type()) as DynamicDelegationRenderer;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(renderer.enginePlayers, isNull);
      // Synthetic properties are ignored (Angular disables the check).
      expect(() => renderer.setProperty(element, '@prop', 'value'), returnsNormally);
    });
  });
}
