// Port of the cases of angular/packages/core/test/acceptance/animation_spec.ts
// about the life of the nodes, over the mock native animation platform.
import 'package:ngx_next/animations_testing.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/animation/utils.dart' show debugLeavingNodesCount;
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'node_animations_test.ngx.dart';

@Component(template: '<div>@if (show()) {<p animate.enter="enter" [animate.leave]="leave()">text</p>}</div>')
class Toggle {
  final show = signal(true);
  final leave = signal<Object?>('leave');
}

@Component(selector: 'leak-cmp', template: 'item')
class Leak {}

@Component(template: '@for (item of items(); track item) {<leak-cmp (animate.leave)="onLeave(\$event)" />}', imports: [Leak])
class Reordered {
  final items = signal([1, 2]);
  void onLeave(AnimationCallbackEvent event) => event.animationComplete();
}

@Component(template: '@for (item of items(); track item) {<div class="row" [animate.leave]="leave()">{{ item }}</div>}')
class EmptyLeave {
  final items = signal(<int>[]);
  final leave = signal<Object?>('');
}

@Directive(selector: '[hostFadeLeave]', host: {'animate.leave': 'leave'})
class HostFadeLeave {}

@Directive(selector: '[hostEmptyLeave]', host: {'[animate.leave]': '""'})
class HostEmptyLeave {}

@Component(template: '''
@if (show()) {<p class="host-active" hostFadeLeave [animate.leave]="''">Host active</p>}
@if (show()) {<p class="template-active" hostEmptyLeave animate.leave="leave">Template active</p>}
''', imports: [HostFadeLeave, HostEmptyLeave])
class ComposedEmptyLeave {
  final show = signal(true);
}

@Component(template: '''
@if (show()) {<div class="outer" [animate.leave]="''"><span class="inner" animate.leave="leave">Inner</span></div>}
''')
class EmptyHostWithDescendant {
  final show = signal(true);
}

@Component(template: '<div>@for (item of items(); track item) {'
    '<p id="item-{{ item }}" animate.enter="enter" animate.leave="leave">{{ item }}</p>}</div>')
class Loop {
  final items = signal([1, 2, 3]);
}

@Component(template: '<div>@for (item of items(); track item) {@if (show()) {'
    '<p (animate.leave)="animate(\$event)">{{ item }}</p>}}</div>')
class NestedListener {
  final items = signal([1, 2, 3]);
  final show = signal(true);
  int calls = 0;
  void animate(AnimationCallbackEvent event) {
    calls++;
    event.animationComplete();
  }
}

@Component(template: '<div>@for (item of items(); track item) {@if (show()) {'
    '<p [animate.enter]="enter" [animate.leave]="leave">{{ item }}</p>}}</div>')
class NestedFunctions {
  final items = signal([1, 2, 3]);
  final show = signal(true);
  // Typed as an object: a signal not called is the warning NG8109.
  final Object enter = signal('enter');
  String leave() => 'leave';
}

@Component(selector: 'wrapper-cmp', template: '<section><ng-content /></section>')
class Wrapper {}

@Component(template: '@if (show()) {<wrapper-cmp animate.leave="leave"><p>Projected</p></wrapper-cmp>}', imports: [Wrapper])
class WithProjection {
  final show = signal(true);
}

@Component(selector: 'projecting-cmp', template: '@if (show()) {<ng-content />}')
class Projecting {
  final show = signal(true);
}

@Component(selector: 'forwarding-cmp', template: '<projecting-cmp><ng-content /></projecting-cmp>', imports: [Projecting])
class Forwarding {}

@Component(template: '''
<projecting-cmp><p class="direct" animate.enter="enter" animate.leave="leave">a</p></projecting-cmp>
<forwarding-cmp><p class="forwarded" animate.enter="enter" animate.leave="leave">b</p></forwarding-cmp>
<projecting-cmp>@if (inner()) {<p class="block" animate.enter="enter" animate.leave="leave">c</p>}</projecting-cmp>
''', imports: [Projecting, Forwarding])
class ProjectedRoots {
  final inner = signal(true);
}

@Component(selector: 'animated-child', template: '@if (show()) {<div class="item" animate.leave="leave">Item</div>}')
class AnimatedChild {
  final show = signal(true);
}

@Component(selector: 'leaving-child', template: '<div class="child" animate.leave="leave">Child</div>')
class LeavingChild {}

@Component(template: '<ng-container>@if (show()) {<leaving-child />}</ng-container>', imports: [LeavingChild])
class ChildInContainer {
  final show = signal(true);
}

@Component(
    selector: 'expandable-cmp',
    template: '@if (open()) {<div class="panel" animate.enter="enter" animate.leave="leave">Panel {{ id }}</div>}')
class Expandable {
  String id = '';
  final open = signal(false);
}

@Component(template: '<expandable-cmp #a /><expandable-cmp #b />', imports: [Expandable])
class Siblings {
  @ViewChild('a')
  late Expandable a;
  @ViewChild('b')
  late Expandable b;
}

void main() {
  late MockNativeAnimationPlatform platform;

  registerTestBedHooks(setUp, tearDown);
  setUp(() {
    platform = MockNativeAnimationPlatform()
      ..classAnimations['enter'] = const ElementAnimationTiming(duration: 500, animationName: 'fade-in')
      ..classAnimations['leave'] = const ElementAnimationTiming(duration: 500, animationName: 'fade-out')
      ..classAnimations['infinite'] =
          const ElementAnimationTiming(duration: 500, iterations: double.infinity, animationName: 'infinite');
    TestBed.configureTestingModule(
        animationsEnabled: true,
        providers: [ValueProvider(PLATFORM_ID, 'browser'), ValueProvider(NativeAnimationPlatform, platform)]);
  });

  /// Runs change detection, the animation frames, and what they resolve.
  Future<void> settle(ComponentFixture<Object?> fixture) async {
    await fixture.whenStable();
    platform.flushAnimationFrames();
    await pumpEventQueue();
  }

  Future<ComponentFixture<C>> create<C>(ComponentDef<C> def) async {
    final fixture = TestBed.createComponent(def);
    await settle(fixture);
    return fixture;
  }

  List<SElement> all(ComponentFixture<Object?> fixture, String selector) =>
      [for (final e in querySelectorAll(fixture.nativeElement, selector)) e as SElement];
  List<String> texts(ComponentFixture<Object?> fixture, String selector) =>
      [for (final e in all(fixture, selector)) textContentOf(e).trim()];

  Future<void> finish(Iterable<SElement> elements) async {
    for (final e in elements) {
      platform.startAnimations(e);
      platform.finishAnimations(e);
    }
    await pumpEventQueue();
  }

  test('the removal waits for the leave animation', () async {
    final fixture = await create(ToggleNgDef);
    final p = all(fixture, 'p').single;
    expect(p.classList.contains('enter'), isTrue);
    await finish([p]);
    expect(p.classList.contains('enter'), isFalse);

    fixture.componentInstance.show.set(false);
    await settle(fixture);
    expect(all(fixture, 'p.leave'), [p]);
    expect(debugLeavingNodesCount, 1);
    await finish([p]);
    expect(all(fixture, 'p'), isEmpty);
    expect(debugLeavingNodesCount, 0);
  });

  test('classes without animations or with infinite ones do not delay the removal', () async {
    for (final classes in ['none', 'infinite']) {
      final fixture = await create(ToggleNgDef);
      fixture.componentInstance.leave.set(classes);
      await settle(fixture);
      fixture.componentInstance.show.set(false);
      await settle(fixture);
      expect(all(fixture, 'p'), isEmpty, reason: classes);
    }
  });

  test('toggling quickly does not duplicate the node', () async {
    final fixture = await create(ToggleNgDef);
    final show = fixture.componentInstance.show;
    for (final value in [false, true, false, true, false, true]) {
      show.set(value);
      await fixture.whenStable();
    }
    await settle(fixture);
    expect(all(fixture, 'p'), hasLength(1));
    expect(all(fixture, 'p.leave'), isEmpty);
  });

  test('an element is removed after the list was reordered', () async {
    final fixture = await create(ReorderedNgDef);
    fixture.componentInstance.items.set([2, 1]);
    await settle(fixture);
    expect(all(fixture, 'leak-cmp'), hasLength(2));
    fixture.componentInstance.items.set([1]);
    await settle(fixture);
    expect(all(fixture, 'leak-cmp'), hasLength(1));
  });

  test('empty class lists keep no leaving nodes', () async {
    final fixture = await create(EmptyLeaveNgDef);
    var next = 0;
    for (final empty in ['', '   ', const <String>[], null]) {
      fixture.componentInstance.leave.set(empty);
      fixture.componentInstance.items.set([next++, next++]);
      await settle(fixture);
      expect(all(fixture, '.row'), hasLength(2));
      fixture.componentInstance.items.set([]);
      await settle(fixture);
      expect(all(fixture, '.row'), isEmpty);
      expect(debugLeavingNodesCount, 0);
    }
  });

  test('an empty class list does not end the other leave animation of the element', () async {
    final fixture = await create(ComposedEmptyLeaveNgDef);
    final elements = all(fixture, 'p');
    expect(elements, hasLength(2));
    fixture.componentInstance.show.set(false);
    await settle(fixture);
    expect(all(fixture, 'p'), elements);
    expect(debugLeavingNodesCount, 2);
    await finish(elements);
    expect(all(fixture, 'p'), isEmpty);
    expect(debugLeavingNodesCount, 0);
  });

  test('an element with an empty class list waits for its descendants', () async {
    final fixture = await create(EmptyHostWithDescendantNgDef);
    final inner = all(fixture, '.inner').single;
    fixture.componentInstance.show.set(false);
    await settle(fixture);
    expect(all(fixture, '.outer'), hasLength(1));
    expect(debugLeavingNodesCount, 2);
    await finish([inner]);
    expect(all(fixture, '.outer'), isEmpty);
    expect(debugLeavingNodesCount, 0);
  });

  group('@for', () {
    test('enter and leave animations of the same check', () async {
      final fixture = await create(LoopNgDef);
      await finish(all(fixture, 'p'));
      fixture.componentInstance.items.set([2, 3, 4]);
      await settle(fixture);
      expect(texts(fixture, 'p.leave'), ['1']);
      expect(texts(fixture, 'p.enter'), ['4']);
      await finish(all(fixture, '.leave, .enter'));
      expect(texts(fixture, 'p'), ['2', '3', '4']);
      expect(all(fixture, '.leave, .enter'), isEmpty);
    });

    test('moves animate nothing', () async {
      final fixture = await create(NestedListenerNgDef);
      fixture.componentInstance.items.set([2, 3, 1]);
      await settle(fixture);
      expect(fixture.componentInstance.calls, 0);
      expect(texts(fixture, 'p'), ['2', '3', '1']);
      fixture.componentInstance.items.set([2, 1]);
      await settle(fixture);
      expect(fixture.componentInstance.calls, 1);
      expect(texts(fixture, 'p'), ['2', '1']);
    });

    test('repeated swaps of nested blocks with functions and signals', () async {
      final fixture = await create(NestedFunctionsNgDef);
      expect(all(fixture, 'p.enter'), hasLength(3));
      await finish(all(fixture, 'p'));
      expect(all(fixture, 'p.enter'), isEmpty);
      final items = fixture.componentInstance.items;
      for (final order in [
        [2, 1, 3],
        [1, 2, 3],
        [2, 1, 3],
      ]) {
        items.set(order);
        await fixture.whenStable();
      }
      await settle(fixture);
      expect(texts(fixture, 'p'), ['2', '1', '3']);
      expect(all(fixture, 'p.leave'), isEmpty);
      items.set([2, 1]);
      await settle(fixture);
      expect(texts(fixture, 'p.leave'), ['3']);
      await finish(all(fixture, 'p.leave'));
      expect(texts(fixture, 'p'), ['2', '1']);
    });
  });

  group('projection', () {
    test('a leaving component keeps its projected content', () async {
      final fixture = await create(WithProjectionNgDef);
      fixture.componentInstance.show.set(false);
      await settle(fixture);
      expect(texts(fixture, 'wrapper-cmp.leave p'), ['Projected']);
      await finish(all(fixture, 'wrapper-cmp'));
      expect(all(fixture, 'wrapper-cmp'), isEmpty);
    });

    test('nodes projected at the root of an embedded view', () async {
      final fixture = await create(ProjectedRootsNgDef);
      final projecting = [
        for (final d in fixture.debugElement.queryAll(By.directive(Projecting))) d.componentInstance! as Projecting
      ];
      expect(projecting, hasLength(3));
      expect(texts(fixture, 'p.enter'), ['a', 'b', 'c']);
      await finish(all(fixture, 'p'));
      for (final p in projecting) {
        p.show.set(false);
      }
      await settle(fixture);
      expect(texts(fixture, 'p.leave'), ['a', 'b', 'c']);
      await finish(all(fixture, 'p'));
      expect(all(fixture, 'p'), isEmpty);
      expect(debugLeavingNodesCount, 0);

      for (final p in projecting) {
        p.show.set(true);
      }
      await settle(fixture);
      expect(texts(fixture, 'p'), ['a', 'b', 'c']);
      expect(all(fixture, 'p.leave'), isEmpty);
    });
  });

  group('queue', () {
    test('an injector destroyed before the queue runs', () async {
      final root = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final child = createEnvironmentInjector(const [], root);
      final ref = createComponent(AnimatedChildNgDef, environmentInjector: child);
      app.attachView(ref.hostView);
      await app.whenStable();
      ref.instance.show.set(false);
      ref.changeDetectorRef.detectChanges();
      child.destroy();
      await app.whenStable();
      platform.flushAnimationFrames();
      await pumpEventQueue();
    });

    test('the animations of child components do not delay a container', () async {
      final fixture = await create(ChildInContainerNgDef);
      expect(all(fixture, '.child'), hasLength(1));
      fixture.componentInstance.show.set(false);
      await settle(fixture);
      expect(all(fixture, '.child'), isEmpty);
    });

    test('an instance leaves while another one of the same template enters', () async {
      final fixture = await create(SiblingsNgDef);
      final Siblings(:a, :b) = fixture.componentInstance;
      a.id = 'A';
      b.id = 'B';
      a.open.set(true);
      await settle(fixture);
      final panel = all(fixture, '.panel').single;
      a.open.set(false);
      b.open.set(true);
      await settle(fixture);
      expect(texts(fixture, '.panel'), ['Panel A', 'Panel B']);
      await finish([panel]);
      expect(texts(fixture, '.panel'), ['Panel B']);
    });
  });
}
