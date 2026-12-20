// Port of angular/packages/core/test/acceptance/signal_debug_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/discovery_utils.dart' show getDirectives;
import 'package:ngx_next/src/core/debug/framework_injector_profiler.dart';
import 'package:ngx_next/src/core/debug/signal_debug.dart';
import 'package:ngx_next/src/core/signals/primitives/graph.dart' show ReactiveNodeKind;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'signal_graph_test.ngx.dart';

@Component(template: '{{ first() }}')
class WithSignal {
  final WritableSignal<int> first = signal(123, debugName: 'first');
}

@Component(template: '')
class WithEffect {
  WithEffect() {
    effect((_) => product = first() * second(), debugName: 'product');
  }
  int product = 0;
  final WritableSignal<int> first = signal(123, debugName: 'first');
  final WritableSignal<int> second = signal(456, debugName: 'second');
}

@Component(template: '{{ product() }}')
class WithComputed {
  final WritableSignal<int> first = signal(123, debugName: 'first');
  final WritableSignal<int> second = signal(456, debugName: 'second');
  late final Signal<int> product = computed(() => first() * second(), debugName: 'product');
}

@Component(template: '')
class WithUnused {
  final WritableSignal<int> first = signal(123, debugName: 'first');
  late final Signal<int> doubled = computed(() => first() * 2, debugName: 'doubled');
}

@Component(template: '')
class WithIndependentEffect {
  final WritableSignal<int> first = signal(123, debugName: 'first');
  final EffectRef ref = effect((_) {}, debugName: 'independent');
}

@Component(template: '')
class Empty {}

@Injectable()
class ExternalService {
  final WritableSignal<int> first = signal(123, debugName: 'first');
  final WritableSignal<int> second = signal(456, debugName: 'second');
}

@Component(template: '{{ service.first() }}', providers: [ExternalService])
class WithService {
  WithService() {
    effect((_) => service.second(), debugName: 'reads second');
  }
  final ExternalService service = inject<ExternalService>(ExternalService);
}

abstract class WithInjector {
  final Injector injector = inject<Injector>(Injector);
}

@Directive(selector: '[dirA]')
class DirectiveA extends WithInjector {
  final WritableSignal<String> value = signal('A', debugName: 'signalA');
  late final EffectRef ref;
  DirectiveA() {
    ref = effect((_) => value(), debugName: 'effectA');
  }
}

@Directive(selector: '[dirB]')
class DirectiveB extends WithInjector {
  final WritableSignal<String> value = signal('B', debugName: 'signalB');
  late final EffectRef ref;
  DirectiveB() {
    ref = effect((_) => value(), debugName: 'effectB');
  }
}

@Component(template: '<div dirA></div>', imports: [DirectiveA])
class WithDirective {}

@Component(template: '<div dirA dirB></div>', imports: [DirectiveA, DirectiveB])
class WithDirectives {}

void userEffect(EffectCleanupRegisterFn onCleanup) {}
int userComputation() => 1;
int userLinked(int source, PreviousValue<int, int>? previous) => source * 2;
int userEarlyRead(EffectCleanupRegisterFn onCleanup) => 1;
int userWrite(Signal<int> previous, EffectCleanupRegisterFn onCleanup) => 1;
int userMixed(Signal<int> previous, EffectCleanupRegisterFn onCleanup) => 1;
void userRead(Signal<int> previous, EffectCleanupRegisterFn onCleanup) {}

@Component(template: '{{ calculated() }}{{ linked() }}')
class WithUserFunctions {
  WithUserFunctions() {
    effect(userEffect, debugName: 'effect');
    afterRenderEffect(userEffect);
    afterRenderEffectPhases(
        RenderEffectPhases.earlyRead(userEarlyRead).write(userWrite).mixedReadWrite(userMixed).read(userRead),
        debugName: 'myRenderEffect');
  }
  final WritableSignal<int> source = signal(1);
  final Signal<int> calculated = computed(userComputation, debugName: 'calculated');
  late final WritableSignal<int> linked =
      linkedSignalFrom<int, int>(source: source.call, computation: userLinked, debugName: 'linked');
}

@Component(template: '{{ display() }}')
class WithErroredComputed {
  final WritableSignal<bool> source = signal(false);
  late final Signal<int> value =
      computed(() => source() ? throw StateError('Computation failed') : 42, debugName: 'value');
  late final Signal<String> display = computed(() {
    try {
      return '${value()}';
    } catch (_) {
      return 'errored';
    }
  });
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  setUp(() {
    setupFrameworkInjectorProfiler();
    TestBed.configureTestingModule(providers: [const ValueProvider(PLATFORM_ID, 'browser')]);
  });
  tearDown(teardownFrameworkInjectorProfiler);

  Future<ComponentFixture<C>> create<C>(ComponentDef<C> def) async {
    final fixture = TestBed.createComponent(def);
    await fixture.whenStable();
    return fixture;
  }

  DebugSignalGraph graphOf(ComponentFixture<Object?> fixture) => getSignalGraph(fixture.componentRef.injector);
  String nameOf(DebugSignalGraphNode node) =>
      node.kind == ReactiveNodeKind.template ? 'template' : node.label ?? node.kind.name;
  Map<String, Object?> nodesOf(DebugSignalGraph graph) => {for (final n in graph.nodes) nameOf(n): n.value};
  Set<String> edgesOf(DebugSignalGraph graph) =>
      {for (final e in graph.edges) '${nameOf(graph.nodes[e.consumer])} -> ${nameOf(graph.nodes[e.producer])}'};

  group('getSignalGraph', () {
    for (final (what, def, nodes, edges) in <(String, ComponentDef<Object?>, Map<String, Object?>, Set<String>)>[
      ('a signal', WithSignalNgDef, {'template': null, 'first': 123}, {'template -> first'}),
      (
        'an effect',
        WithEffectNgDef,
        {'product': null, 'first': 123, 'second': 456},
        {'product -> first', 'product -> second'}
      ),
      (
        'a computed',
        WithComputedNgDef,
        {'template': null, 'product': 123 * 456, 'first': 123, 'second': 456},
        {'template -> product', 'product -> first', 'product -> second'}
      ),
      ('unused nodes', WithUnusedNgDef, {}, {}),
      ('an effect without dependencies', WithIndependentEffectNgDef, {'independent': null}, {}),
      ('nothing', EmptyNgDef, {}, {}),
      (
        'the signals of a service',
        WithServiceNgDef,
        {'template': null, 'reads second': null, 'first': 123, 'second': 456},
        {'template -> first', 'reads second -> second'}
      ),
    ]) {
      test('of a component with $what', () async {
        final graph = graphOf(await create(def));
        expect(nodesOf(graph), nodes);
        expect(edgesOf(graph), edges);
      });
    }

    for (final (what, def, nodes, edges) in <(String, ComponentDef<Object?>, Map<String, Object?>, Set<String>)>[
      ('a directive', WithDirectiveNgDef, {'effectA': null, 'signalA': 'A'}, {'effectA -> signalA'}),
      (
        'several directives',
        WithDirectivesNgDef,
        {'effectA': null, 'signalA': 'A', 'effectB': null, 'signalB': 'B'},
        {'effectA -> signalA', 'effectB -> signalB'}
      ),
    ]) {
      test('of an element with $what', () async {
        final fixture = await create(def);
        final directives = getDirectives(querySelectorAll(fixture.nativeElement, 'div').single);
        for (final directive in directives.cast<WithInjector>()) {
          final graph = getSignalGraph(directive.injector);
          expect(nodesOf(graph), nodes);
          expect(edgesOf(graph), edges);
        }
      });
    }

    test('forgets destroyed effects', () async {
      await create(EmptyNgDef);
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      List<Object?> tracked() => getFrameworkDIDebugData().resolverToEffects[app.injector] ?? const [];
      expect(tracked(), isEmpty);
      for (final destroy in [
        runInInjectionContext(app.injector, () => effect((_) {})).destroy,
        afterRenderEffect((_) {}, injector: app.injector).destroy,
      ]) {
        expect(tracked(), isNotEmpty);
        destroy();
      }
      expect(tracked(), isEmpty);
    });

    test('names the phases and gives the functions of the user', () async {
      final graph = graphOf(await create(WithUserFunctionsNgDef));
      final functions = {for (final n in graph.nodes) nameOf(n): n.debuggableFn};
      expect(functions, {
        'template': anything,
        'signal': null,
        'calculated': userComputation,
        'linked': userLinked,
        'effect': userEffect,
        'afterRenderEffect - MixedReadWrite phase': userEffect,
        'myRenderEffect - EarlyRead phase': userEarlyRead,
        'myRenderEffect - Write phase': userWrite,
        'myRenderEffect - MixedReadWrite phase': userMixed,
        'myRenderEffect - Read phase': userRead,
      });
    });
  });

  // Angular also spies `WeakRef.deref` to simulate a collected signal.
  group('toggleWatchSignal', () {
    final log = <String>[];
    setUp(log.clear);
    void toggle(String id) => toggleWatchSignal(id, log: log.add);
    List<String> takeLog() {
      final taken = List.of(log);
      log.clear();
      return taken;
    }

    test('logs the values of a signal until it is toggled again', () async {
      final fixture = await create(WithSignalNgDef);
      DebugSignalGraphNode node() => graphOf(fixture).nodes.singleWhere((n) => n.label == 'first');
      expect(node().watched, isFalse);
      toggle(node().id);
      expect(takeLog(), ['[first]: 123']);
      expect(node().watched, isTrue);
      fixture.componentInstance.first.set(200);
      await fixture.whenStable();
      expect(takeLog(), ['[first]: 200']);
      toggle(node().id);
      expect(node().watched, isFalse);
      fixture.componentInstance.first.set(300);
      await fixture.whenStable();
      expect(takeLog(), isEmpty);
    });

    test('warns about unknown ids', () {
      toggle('non-existent-id-99999');
      expect(takeLog(), [contains('Could not find signal with ID "non-existent-id-99999"')]);
    });

    test('logs the error of a computed', () async {
      final fixture = await create(WithErroredComputedNgDef);
      toggle(graphOf(fixture).nodes.singleWhere((n) => n.label == 'value').id);
      expect(takeLog(), ['[value]: 42']);
      fixture.componentInstance.source.set(true);
      await fixture.whenStable();
      expect(takeLog(), ['[value (error)]: Bad state: Computation failed']);
    });
  });
}
