// Port of angular/packages/core/test/acceptance/control_flow_utils_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/debug.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'control_flow_test.ngx.dart';

@Component(template: r'''
<section>
  @defer (when false) { Loaded }
  @for (item of list; track $index) { <p>{{ item }}</p> }
</section>
''')
class Both {
  final list = [1, 2, 3];
}

@Component(template: r'''
<section>
  @defer (when false) { Loaded } @placeholder { Placeholder } @loading { Loading }
</section>
''')
class States {}

@Component(template: r'''
@defer (when false) { No connected }
@defer (when false) { Has loading } @loading (minimum 2s; after 1s) { Loading }
@defer (when false) { Has all } @placeholder (minimum 500) { Placeholder } @loading { Loading } @error { Error }
''')
class Connected {}

@Component(template: r'''
<section>
  @defer (when false; on timer(500); on interaction) { Loaded } @placeholder { <button>Load</button> }
</section>
''')
class Triggers {}

@Component(template: r'''
<section>
  <div><header>@defer (when false) { Loaded } @placeholder { Placeholder }</header></div>
  @defer (when false) { Loaded } @placeholder { Placeholder }
</section>
<button>Hello</button>
''')
class Under {}

@Component(template: r'''
<section>
  @if (true) {
    <div>
      @switch (1) {
        @case (1) { @if (true) { @defer (when false) { Loaded } @placeholder { Placeholder } } }
      }
    </div>
  }
</section>
''')
class Embedded {}

@Component(template: r'''
<section>
  @defer (when false) {
    Loaded root
    @defer (when false) { Loaded inner } @placeholder { Placeholder inner }
  } @placeholder { Placeholder root }
</section>
''')
class Nested {}

@Component(template: r'''
Before
@defer (when false) { <button>One</button> Loaded <span>Two</span> } @placeholder { Placeholder text }
After
''')
class RootNodes {}

@Component(template: r'''
<section>
  @for (item of list; track item) { <p>{{ item }}</p> }
  @for (item of list; track trackFn()) { <p>{{ item }}</p> }
  @for (item of list; track $index) { <p>{{ item }}</p> } @empty { <p>No items</p> }
</section>
''')
class Tracks {
  final list = [1, 2, 3];
  int _next = 0;
  int trackFn() => _next++;
}

@Component(template: r'''
<section>
  @for (item of one; track $index) {
    <p>{{ item }}</p>
    @for (item of two; track $index) { <p>{{ item }}</p> }
  }
  <div>@for (item of three; track $index) { <p>{{ item }}</p> }</div>
</section>
''')
class NestedFor {
  final one = [1, 2];
  final two = [1, 2, 3];
  final three = [1];
}

@Component(selector: 'cf-child', template: '@for (item of [1]; track item) { <i></i> }')
class Child {}

@Component(template: r'''
@for (item of [1, 2]; track item) { <b></b> }
<cf-child />
@for (item of [1, 2, 3]; track item) { <u></u> }
''', imports: [Child])
class WithChild {}

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(() => TestBed.configureTestingModule(deferBlockBehavior: DeferBlockBehavior.manual));

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();

  List<DeferBlockData> defers(Object node) => [...getControlFlowBlocks(node).cast<DeferBlockData>()];
  List<ForLoopBlockData> loops(Object node) => [...getControlFlowBlocks(node).cast<ForLoopBlockData>()];
  List<String> texts(ControlFlowBlock block) => [for (final n in block.rootNodes) textContentOf(n).trim()];

  test('gets all the control flow blocks', () {
    final blocks = getControlFlowBlocks(create(BothNgDef).nativeElement);
    expect(blocks, [isA<DeferBlockData>(), isA<ForLoopBlockData>()]);
  });

  group('@defer', () {
    test('the current state', () async {
      final fixture = create(StatesNgDef);
      final block = (await fixture.getDeferBlocks()).single;
      expect(defers(fixture.nativeElement).single.state, 'placeholder');
      await block.render(DeferBlockState.loading);
      expect(defers(fixture.nativeElement).single.state, 'loading');
      await block.render(DeferBlockState.complete);
      expect(defers(fixture.nativeElement).single.state, 'complete');
    });

    test('the connected blocks', () {
      final blocks = defers(create(ConnectedNgDef).nativeElement);
      expect([for (final b in blocks) (b.loadingBlock, b.placeholderBlock, b.hasErrorBlock)], [
        (
          (exists: false, minimumTime: null, afterTime: null),
          (exists: false, minimumTime: null),
          false,
        ),
        (
          (exists: true, minimumTime: 2000, afterTime: 1000),
          (exists: false, minimumTime: null),
          false,
        ),
        (
          (exists: true, minimumTime: null, afterTime: null),
          (exists: true, minimumTime: 500),
          true,
        ),
      ]);
      expect(blocks.first.state, 'initial');
      expect(blocks.first.rootNodes, isEmpty);
      expect(blocks.first.incrementalHydrationState, 'not-configured');
    });

    test('the registered triggers', () {
      expect(defers(create(TriggersNgDef).nativeElement).single.triggers,
          ['on interaction', 'on timer(500ms)', 'when <expression>']);
    });

    test('the blocks under a node only', () async {
      final fixture = create(UnderNgDef);
      final blocks = await fixture.getDeferBlocks();
      await blocks[1].render(DeferBlockState.complete);
      Object q(String selector) => querySelector(fixture.nativeElement, selector)!;
      expect([for (final b in defers(q('section'))) b.state], ['placeholder', 'complete']);
      expect([for (final b in defers(q('header'))) b.state], ['placeholder']);
      expect(defers(q('button')), isEmpty);
    });

    test('blocks inside embedded views', () {
      expect(defers(create(EmbeddedNgDef).nativeElement).single.state, 'placeholder');
    });

    test('blocks nested in a block', () async {
      final fixture = create(NestedNgDef);
      expect([for (final b in defers(fixture.nativeElement)) b.state], ['placeholder']);
      await (await fixture.getDeferBlocks()).single.render(DeferBlockState.complete);
      fixture.detectChanges();
      expect([for (final b in defers(fixture.nativeElement)) b.state], ['complete', 'placeholder']);
    });

    test('the host and root nodes', () async {
      final fixture = create(RootNodesNgDef);
      var block = defers(fixture.nativeElement).single;
      expect(texts(block), ['Placeholder text']);
      expect(debugNodeAdapter.nodeType(block.hostNode), 8);
      await (await fixture.getDeferBlocks()).single.render(DeferBlockState.complete);
      block = defers(fixture.nativeElement).single;
      expect(texts(block), ['One', 'Loaded', 'Two']);
    });
  });

  group('@for', () {
    test('the items, track expression and @empty block', () {
      final blocks = loops(create(TracksNgDef).nativeElement);
      expect([for (final b in blocks) (b.trackExpression, b.hasEmptyBlock)],
          [('item', false), ('function', false), (r'$index', true)]);
      expect(blocks.first.items, [1, 2, 3]);
      expect(texts(blocks.first), ['1', '2', '3']);
      expect(debugNodeAdapter.nodeType(blocks.first.hostNode), 8);
    });

    test('nested blocks', () {
      final blocks = loops(create(NestedForNgDef).nativeElement);
      expect([for (final b in blocks) b.items.length], [2, 3, 3, 1]);
    });

    test('the blocks of child components, in template order', () {
      final fixture = create(WithChildNgDef);
      expect([for (final b in loops(fixture.nativeElement)) b.items.length], [2, 1, 3]);
      expect([for (final b in loops(querySelector(fixture.nativeElement, 'cf-child')!)) b.items.length], [1]);
    });
  });
}
