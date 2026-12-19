// Port of angular/packages/core/test/acceptance/after_render_effect_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/render/after_render.dart' show AfterRenderEffectDebug;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';
import 'util.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);

  late ApplicationRef app;
  late List<String> entries;

  setUp(() {
    log.clear();
    entries = [];
    TestBed.configureTestingModule(providers: [browser]);
    app = TestBed.inject<ApplicationRef>(ApplicationRef);
  });

  RenderEffectPhases allPhases() => RenderEffectPhases.earlyRead((_) => entries.add('earlyRead'))
      .write((_, __) => entries.add('write'))
      .mixedReadWrite((_, __) => entries.add('mixedReadWrite'))
      .read((_, __) => entries.add('read'));

  test('should support a single callback in the mixedReadWrite phase', () {
    afterNextRender(() => entries.add('before'), injector: app.injector);
    afterRenderEffect((_) => entries.add('mixedReadWrite'), injector: app.injector);
    afterNextRender(() => entries.add('after'), injector: app.injector);
    app.tick();
    expect(entries, ['before', 'mixedReadWrite', 'after']);
  });

  test('should run once, and not when not dirty', () {
    afterRenderEffectPhases(allPhases(), injector: app.injector);
    app.tick();
    expect(entries, ['earlyRead', 'write', 'mixedReadWrite', 'read']);
    app.tick();
    expect(entries, hasLength(4));
  });

  test('should run when made dirty via signal', () {
    final count = signal(0);
    afterRenderEffectPhases(
        RenderEffectPhases.earlyRead((_) => entries.add('earlyRead: ${count()}'))
            .write((_, __) => entries.add('write')),
        injector: app.injector);
    app.tick();
    entries.clear();
    count.set(1);
    app.tick();
    expect(entries, ['earlyRead: 1']);
  });

  test('should not run when not actually dirty from signals', () {
    final count = signal(0);
    final isEven = computed(() => count() % 2 == 0);
    afterRenderEffect((_) => entries.add('earlyRead: ${isEven()}'),
        phase: AfterRenderPhase.earlyRead, injector: app.injector);
    app.tick();
    entries.clear();
    count.set(2);
    app.tick();
    expect(entries, isEmpty);
  });

  test('should pass data from one phase to the next via signal', () {
    final count = signal(0);
    afterRenderEffectPhases(
        RenderEffectPhases.earlyRead((_) => count() % 2 == 0)
            .write((isEven, _) => entries.add('isEven: ${isEven()}')),
        injector: app.injector);
    app.tick();
    entries.clear();
    for (final v in [1, 2, 4]) {
      count.set(v);
      app.tick();
    }
    expect(entries, ['isEven: false', 'isEven: true']);
  });

  test('should run cleanup functions before re-running phase effects', () {
    final count = signal(0);
    afterRenderEffectPhases(
        RenderEffectPhases.earlyRead((onCleanup) {
          onCleanup(() => entries.add('cleanup earlyRead'));
          entries.add('earlyRead: ${count()}');
          return count() % 2 == 0;
        }).write((isEven, onCleanup) {
          onCleanup(() => entries.add('cleanup write'));
          entries.add('write: ${isEven()}');
        }),
        injector: app.injector);
    List<String> run([int? value]) {
      entries.clear();
      if (value != null) count.set(value);
      app.tick();
      return List.of(entries);
    }

    expect(run(), ['earlyRead: 0', 'write: true']);
    expect(run(1), ['cleanup earlyRead', 'earlyRead: 1', 'cleanup write', 'write: false']);
    expect(run(3), ['cleanup earlyRead', 'earlyRead: 3']);
    expect(run(4), ['cleanup earlyRead', 'earlyRead: 4', 'cleanup write', 'write: true']);
  });

  test('should disconnect from the graph and run cleanups when destroyed', () {
    final count = signal(0);
    final ref = afterRenderEffectPhases(
        RenderEffectPhases.earlyRead((onCleanup) {
          onCleanup(() => entries.add('cleanup earlyRead'));
          return count();
        }).write((v, onCleanup) {
          onCleanup(() => entries.add('cleanup write'));
          return v();
        }).mixedReadWrite((v, onCleanup) {
          onCleanup(() => entries.add('cleanup mixedReadWrite'));
          return v();
        }).read((v, onCleanup) {
          onCleanup(() => entries.add('cleanup read'));
          v();
        }),
        injector: app.injector);
    app.tick();
    expect(entries, isEmpty);

    final nodes = (ref as AfterRenderEffectDebug).nodes;
    expect(nodes.take(3).map((n) => n!.consumers), everyElement(isNotNull));
    expect(nodes[3]!.producers, isNotNull);
    expect(nodes[0]!.debugName, 'afterRenderEffect - EarlyRead phase');

    ref.destroy();
    expect(entries, ['cleanup earlyRead', 'cleanup write', 'cleanup mixedReadWrite', 'cleanup read']);
    expect(nodes.take(3).map((n) => n!.consumers), everyElement(isNull));
    expect(nodes[3]!.producers, isNull);
  });

  test('should schedule CD when dirty', () async {
    final count = signal(0);
    afterRenderEffect((_) => entries.add('earlyRead: ${count()}'),
        phase: AfterRenderPhase.earlyRead, injector: app.injector);
    await app.whenStable();
    expect(entries, ['earlyRead: 0']);
    count.set(1);
    await app.whenStable();
    expect(entries, ['earlyRead: 0', 'earlyRead: 1']);
  });

  test('should cause a re-run for hooks that re-dirty themselves', () {
    final count = signal(0);
    afterRenderEffect((_) {
      entries.add('counter: ${count()}');
      if (count() == 1) count.set(0);
    }, phase: AfterRenderPhase.earlyRead, injector: app.injector);
    app.tick();
    entries.clear();
    count.set(1);
    app.tick();
    expect(entries, ['counter: 1', 'counter: 0']);
  });

  test('should cause a re-run for hooks that re-dirty earlier hooks', () {
    final count = signal(0);
    afterRenderEffectPhases(
        RenderEffectPhases.earlyRead((_) {
          entries.add('earlyRead: ${count()}');
          return count();
        }).write((value, _) {
          entries.add('write: ${value()}');
          if (value() == 1) count.set(0);
        }),
        injector: app.injector);
    app.tick();
    entries.clear();
    count.set(1);
    app.tick();
    expect(entries, ['earlyRead: 1', 'write: 1', 'earlyRead: 0', 'write: 0']);
  });

  test('should not run later hooks when an earlier hook is re-dirtied', () {
    final count = signal(0);
    afterRenderEffectPhases(
        RenderEffectPhases.earlyRead((_) {
          final value = count();
          entries.add('earlyRead: $value');
          if (value == 1) count.set(0);
          return value;
        }).write((value, _) => entries.add('write: ${value()}')),
        injector: app.injector);
    app.tick();
    entries.clear();
    count.set(1);
    app.tick();
    expect(entries, ['earlyRead: 1', 'earlyRead: 0', 'write: 0']);
  });

  test('runs all phases in order for a sequence registered while hooks are executing', () async {
    // A `write` hook creates and checks a component that registers its own
    // effect, like a custom element connecting during a render phase.
    afterNextRender(() {
      createAndAttach(InnerEffectCmpNgDef).changeDetectorRef.detectChanges();
    }, phase: AfterRenderPhase.write, injector: app.injector);
    app.tick();
    await app.whenStable();
    expect(log, ['inner earlyRead', 'inner write: from earlyRead']);
  });
}
