// ngx tests (no direct Angular counterpart: Angular covers these paths in the
// engine/integration specs): stagger(), animateChild() with sub
// instructions, stretched starting keyframes, useAnimation() delays and
// transition matcher functions.
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_timeline_instruction.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_transition_expr.dart';
import 'package:ngx_next/src/animations/browser/dsl/element_instruction_map.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/errors.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

void describe(String name, void Function() body) => t.group(name, body);

List<AnimationTimelineInstruction> build(Object element, Object steps,
        [AnimationOptions options = const AnimationOptions(), ElementInstructionMap? sub]) =>
    Animation(MockAnimationDriver(), steps).buildTimelines(element, <StyleDataMap>[], <StyleDataMap>[], options, sub);

bool _toB(Object? from, Object? to, Object? element, Map<String, Object?> params) => to == 'b';

void main() {
  late SElement root;
  late SElement c1;
  late SElement c2;

  setUp(() {
    final doc = SDocument();
    root = SElement('div');
    c1 = SElement('div');
    c2 = SElement('div');
    doc.body.appendChild(root);
    root
      ..appendChild(c1)
      ..appendChild(c2);
  });

  describe('stagger()', () {
    test('delays each queried element', () {
      final players = build(root, const [
        query('div', [
          stagger(100, [
            style({'opacity': 0}),
            animate(1000, style({'opacity': 1})),
          ]),
        ]),
      ]);
      expect(players.map((p) => p.element), [c1, c2]);
      expect(players.map((p) => p.delay), [0, 100]);
      expect(players.map((p) => p.duration), [1000, 1000]);
    });

    test('negative timings reverse the order', () {
      final players = build(root, const [
        query('div', [
          stagger(-100, [
            style({'opacity': 0}),
            animate(1000, style({'opacity': 1})),
          ]),
        ]),
      ]);
      expect(players.map((p) => p.delay), [100, 0]);
    });

    test('must be used inside of query()', () {
      expect(() => build(root, const [stagger(100, [])]),
          throwsA(isA<RuntimeError>().having((e) => e.toString(), 'message', contains('NG03013'))));
    });
  });

  describe('animateChild()', () {
    ElementInstructionMap subInstructions({bool stretch = false, num delay = 0}) {
      final instruction = createTimelineInstruction(
          c1,
          [
            {'opacity': 0, 'offset': 0},
            {'opacity': 0.5, 'offset': 0.5},
            {'opacity': 1, 'offset': 1},
          ],
          [],
          ['opacity'],
          1000,
          delay)
        ..stretchStartingKeyframe = stretch;
      return ElementInstructionMap()..append(c1, [instruction]);
    }

    test('appends the sub instructions of the queried elements', () {
      final players = build(root, const [query('div', animateChild())], const AnimationOptions(), subInstructions());
      expect(players.length, 1);
      final p = players.single;
      expect(p.element, same(c1));
      expect(p.subTimeline, isTrue);
      expect(p.duration, 1000);
      expect(p.delay, 0);
      expect(p.postStyleProps, ['opacity']);
    });

    test('a zero duration skips the child animations', () {
      final players = build(root, const [query('div', animateChild(AnimateChildOptions(duration: 0)))],
          const AnimationOptions(), subInstructions());
      expect(players.single.element, same(root));
      expect(players.single.keyframes, isEmpty);
    });

    test('delay and duration overrides', () {
      final players = build(root, const [query('div', animateChild(AnimateChildOptions(duration: 500, delay: '1s')))],
          const AnimationOptions(), subInstructions());
      expect(players.single.duration, 500);
      expect(players.single.delay, 1000);
    });

    test('stretches the starting keyframe over the delay', () {
      final players = build(root, const [query('div', animateChild())], const AnimationOptions(),
          subInstructions(stretch: true, delay: 1000));
      final p = players.single;
      expect(p.delay, 0);
      expect(p.duration, 2000);
      expect(p.easing, '');
      expect(p.keyframes.map((k) => k['offset']), [0, 0.5, 0.75, 1]);
      expect(p.keyframes.map((k) => k['opacity']), [0, 0, 0.5, 1]);
    });
  });

  test('useAnimation() delays (with params)', () {
    const ref = animation([
      style({'width': 0}),
      animate(1000, style({'width': 100})),
    ], AnimationOptions(delay: '{{ d }}', params: {'d': '200ms'}));
    final players = build(root, const [useAnimation(ref, AnimationOptions(delay: 100))]);
    final p = players.last;
    expect(p.delay, 300);
    expect(p.duration, 1000);
  });

  test('the root delay option delays the timeline', () {
    final players = build(
        root,
        const [
          style({'width': 0}),
          animate(1000, style({'width': 100})),
        ],
        const AnimationOptions(delay: '1s'));
    expect(players.single.delay, 1000);
  });

  describe('parseTransitionExpr', () {
    test(':increment / :decrement', () {
      final errors = <RuntimeError>[];
      final inc = parseTransitionExpr(':increment', errors).single;
      final dec = parseTransitionExpr(':decrement', errors).single;
      expect(errors, isEmpty);
      expect(inc(1, 2, null, {}), isTrue);
      expect(inc('2', '1', null, {}), isFalse);
      expect(dec(2, '1', null, {}), isTrue);
      expect(inc('a', 'b', null, {}), isFalse);
    });

    test('matcher functions (four and two arguments)', () {
      final errors = <RuntimeError>[];
      final m4 = parseTransitionExpr(_toB, errors).single;
      expect(m4('a', 'b', null, {}), isTrue);
      final m2 = parseTransitionExpr((Object? from, Object? to) => from == 'a', errors).single;
      expect(m2('a', 'x', null, {}), isTrue);
      expect(m2('x', 'a', null, {}), isFalse);
    });

    test('loose equality of state names and values', () {
      final m = parseTransitionExpr('1 => 0', []).single;
      expect(m(1, 0, null, {}), isTrue);
      expect(m('1', '0', null, {}), isTrue);
      expect(m(true, false, null, {}), isTrue);
      expect(m(2, 0, null, {}), isFalse);
      final any = parseTransitionExpr('* <=> *', []);
      expect(any.length, 1);
    });
  });
}
