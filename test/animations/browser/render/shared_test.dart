// ngx tests for render/shared.ts, render/special_cased_styles.ts, util.ts and
// the mock driver (Angular covers them through the engine and browser
// specs).
import 'package:ngx_next/src/animations/animation_event.dart';
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/style_normalization/animation_style_normalizer.dart';
import 'package:ngx_next/src/animations/browser/dsl/style_normalization/web_animations_style_normalizer.dart';
import 'package:ngx_next/src/animations/browser/render/animation_dom.dart';
import 'package:ngx_next/src/animations/browser/render/animation_driver.dart';
import 'package:ngx_next/src/animations/browser/render/shared.dart';
import 'package:ngx_next/src/animations/browser/render/special_cased_styles.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/browser/util.dart' hide normalizeKeyframes;
import 'package:ngx_next/src/animations/errors.dart';
import 'package:ngx_next/src/animations/players/animation_group_player.dart';
import 'package:ngx_next/src/animations/players/animation_player.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

import '../shared.dart';

void describe(String name, void Function() body) => t.group(name, body);

void main() {
  final dom = AnimationDom.platform;
  late SDocument document;
  late SElement root;
  late SElement child;

  setUp(() {
    document = SDocument();
    root = SElement('div')..addClass('root');
    child = SElement('p')..addClass('child');
    document.body.appendChild(root);
    root.appendChild(child);
  });

  describe('shared', () {
    test('optimizeGroupPlayer', () {
      expect(optimizeGroupPlayer([]), isA<NoopAnimationPlayer>());
      final p = NoopAnimationPlayer();
      expect(optimizeGroupPlayer([p]), same(p));
      expect(optimizeGroupPlayer([p, NoopAnimationPlayer()]), isA<AnimationGroupPlayer>());
    });

    test('normalizeKeyframes replaces pre/post styles and merges keyframes with the same offset', () {
      final keyframes = <StyleDataMap>[
        {'width': PRE_STYLE, 'height': 10, 'offset': 0},
        {'opacity': '0.5', 'offset': 0},
        {'width': AUTO_STYLE, 'height': '20px', 'offset': 1},
      ];
      final result =
          normalizeKeyframes(const WebAnimationsStyleNormalizer(), keyframes, {'width': '5px'}, {'width': '50px'});
      expect(result, [
        {'width': '5px', 'height': '10px', 'offset': 0, 'opacity': '0.5'},
        {'width': '50px', 'height': '20px', 'offset': 1},
      ]);
    });

    test('normalizeKeyframes throws animationFailed on normalization errors', () {
      expect(
          () => normalizeKeyframes(const WebAnimationsStyleNormalizer(), [
                {'width': '50', 'offset': 0}
              ]),
          throwsErrorMatching(RegExp(r'NG03502: Unable to animate due to the following errors:\n - NG03005')));
    });

    test('listenOnPlayer / copyAnimationEvent', () {
      final player = NoopAnimationPlayer(100, 20)..disabled = true;
      final base = makeAnimationEvent(root, 'trig', 'a', 'b')..internalData = 7;
      final events = <AnimationEvent?>[];
      listenOnPlayer(player, 'start', base, events.add);
      listenOnPlayer(player, 'done', base, events.add);
      listenOnPlayer(player, 'destroy', null, events.add);
      player.destroy();
      expect(events.length, 3);
      expect(events[0]!.phaseName, 'start');
      expect(events[0]!.totalTime, 120);
      expect(events[0]!.disabled, true);
      expect(events[0]!.internalData, 7);
      expect(events[0]!.fromState, 'a');
      expect(events[1]!.phaseName, 'done');
      expect(events[2], isNull);
    });

    test('getOrSetDefaultValue', () {
      final map = <String, List<int>>{};
      final a = getOrSetDefaultValue(map, 'k', <int>[1]);
      final b = getOrSetDefaultValue(map, 'k', <int>[2]);
      expect(a, same(b));
      expect(b, [1]);
    });

    test('parseTimelineCommand', () {
      expect(parseTimelineCommand('@123:play'), ('123', 'play'));
    });

    test('getParentElement / containsElement / invokeQuery', () {
      expect(getParentElement(dom, child), same(root));
      expect(getParentElement(dom, root), same(document.body));
      // the document element stops the walk
      expect(getParentElement(dom, document.body), isNull);
      expect(containsElement(dom, root, child), isTrue);
      expect(containsElement(dom, child, root), isFalse);
      expect(containsElement(dom, root, root), isTrue);
      expect(invokeQuery(dom, root, '.child', true), [child]);
      expect(invokeQuery(dom, root, 'p', false), [child]);
      expect(invokeQuery(dom, root, 'span', false), isEmpty);
    });

    test('validateStyleProperty / validateWebAnimatableStyleProperty / hypenatePropsKeys', () {
      expect(validateStyleProperty(dom, 'width'), isTrue);
      expect(validateStyleProperty(dom, 'display'), isTrue);
      expect(validateStyleProperty(dom, 'abc'), isFalse);
      expect(validateWebAnimatableStyleProperty('width'), isTrue);
      expect(validateWebAnimatableStyleProperty('display'), isFalse);
      expect(hypenatePropsKeys({'backgroundColor': 'red', 'width': 1}), {'background-Color': 'red', 'width': 1});
    });
  });

  describe('util', () {
    test('resolveTiming', () {
      final errors = <RuntimeError>[];
      final t1 = resolveTiming('1s 100ms ease-out', errors);
      expect([t1.duration, t1.delay, t1.easing], [1000, 100, 'ease-out']);
      final t2 = resolveTiming(250, errors);
      expect([t2.duration, t2.delay, t2.easing], [250, 0, '']);
      expect(errors, isEmpty);
      resolveTiming('-1s', errors);
      expect(errors.map((e) => e.code), [3000, 3100]);
      expect(resolveTimingValue('2.5s'), 2500);
      expect(resolveTimingValue('abc'), 0);
    });

    test('interpolateParams / extractStyleParams', () {
      final errors = <RuntimeError>[];
      expect(interpolateParams('{{ a }}px {{b}}', {'a': 1, 'b': 'x'}, errors), '1px x');
      expect(interpolateParams(5, {}, errors), 5);
      expect(errors, isEmpty);
      expect(interpolateParams('{{ c }}', {}, errors), '');
      expect(errors.single.code, 3003);
      expect(extractStyleParams('{{ a }} and {{b}}'), ['a', 'b']);
      expect(extractStyleParams(1), isEmpty);
    });

    test('dashCaseToCamelCase / camelCaseToDashCase', () {
      expect(dashCaseToCamelCase('border-top-width'), 'borderTopWidth');
      expect(camelCaseToDashCase('borderTopWidth'), 'border-top-width');
    });

    test('normalizeStyles copies the first map of a list', () {
      expect(
          normalizeStyles([
            {'a': 1},
            {'b': 2}
          ]),
          {'a': 1});
      expect(normalizeStyles(<StyleDataMap>[]), isEmpty);
    });

    test('setStyles / eraseStyles / balancePreviousStylesIntoKeyframes', () {
      final former = <String, Object>{};
      setStyles(dom, root, {'background-color': 'red', 'width': 10}, former);
      expect(root.getStyle('background-color'), 'red');
      expect(root.getStyle('width'), '10');
      expect(former, {'background-color': '', 'width': ''});
      eraseStyles(dom, root, {'width': 0});
      expect(root.getStyle('width'), isNull);

      root.setStyle('height', '30px');
      final keyframes = <StyleDataMap>[
        {'opacity': 0},
        {'opacity': 1},
      ];
      balancePreviousStylesIntoKeyframes(dom, root, keyframes, {'height': '5px', 'opacity': 0.5});
      expect(keyframes, [
        {'opacity': 0.5, 'height': '5px'},
        {'opacity': 1, 'height': '30px'},
      ]);
    });
  });

  describe('SpecialCasedStyles', () {
    test('applies the non animatable styles at start/finish and restores them on destroy', () {
      root.setStyle('display', 'inline');
      final styles = packageNonAnimatableStyles(dom, root, <StyleDataMap>[
        {'display': 'block', 'width': 1},
        {'position': 'absolute'},
      ])!;
      expect(
          packageNonAnimatableStyles(dom, root, <StyleDataMap>[
            {'width': 1}
          ]),
          isNull);

      styles.start();
      expect(root.getStyle('display'), 'block');
      styles.finish();
      expect(root.getStyle('position'), 'absolute');
      styles.destroy();
      expect(root.getStyle('display'), 'inline');
      // As in Angular, finish() clears the end styles, so destroy() does not
      // erase them.
      expect(root.getStyle('position'), 'absolute');
    });
  });

  describe('drivers', () {
    test('NoopAnimationDriver', () {
      final driver = NoopAnimationDriver();
      expect(driver.dom, same(AnimationDom.platform));
      expect(driver.computeStyle(root, 'width', 'x'), 'x');
      expect(driver.computeStyle(root, 'width'), '');
      expect(driver.validateAnimatableStyleProperty('display'), isTrue);
      expect(driver.query(root, 'p', true), [child]);
      expect(driver.containsElement(root, child), isTrue);
      expect(driver.getParentElement(child), same(root));
      final player = driver.animate(root, [], 100, 50);
      expect(player, isA<NoopAnimationPlayer>());
      expect(player.totalTime, 150);
    });

    test('MockAnimationDriver logs players and snapshots styles before destroy', () {
      MockAnimationDriver.log = [];
      final driver = MockAnimationDriver();
      expect(driver.validateAnimatableStyleProperty('display'), isFalse);
      expect(driver.validateAnimatableStyleProperty('backgroundColor'), isTrue);

      final p1 = driver.animate(
          root,
          [
            {'width': 0, 'offset': 0},
            {'width': 100, 'offset': 1},
          ],
          1000,
          0);
      expect(MockAnimationDriver.log, [p1]);
      p1.play();
      p1.beforeDestroy!();
      expect(p1.currentSnapshot, {'width': AUTO_STYLE});
      p1.finish();
      p1.beforeDestroy!();
      expect(p1.currentSnapshot, {'width': 100});

      final p2 = driver.animate(root, [], 0, 0, null, [p1]);
      expect(p2.previousStyles, {'width': 100});
      expect(p2.easing, '');
    });
  });

  test('NoopAnimationStyleNormalizer keeps values', () {
    const n = NoopAnimationStyleNormalizer();
    expect(n.normalizePropertyName('border-width', []), 'border-width');
    expect(n.normalizeStyleValue('width', 'width', 10, []), 10);
  });
}
