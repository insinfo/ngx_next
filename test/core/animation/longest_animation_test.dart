// Port of angular/packages/core/test/animation/longest_animation_spec.ts,
// over the mock native animation platform.
import 'package:ngx_next/animations_testing.dart';
import 'package:ngx_next/src/core/animation/interfaces.dart';
import 'package:ngx_next/src/core/animation/longest_animation.dart';
import 'package:ngx_next/src/core/animation/platform.dart';
import 'package:ngx_next/src/core/animation/utils.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart';

Map<String, Object?> _longest(MockNativeAnimationPlatform platform, Object el) {
  final l = platform.stateOf(el)?.longest;
  return l == null
      ? const {}
      : {'animationName': l.animationName, 'propertyName': l.propertyName, 'duration': l.duration};
}

void main() {
  late MockNativeAnimationPlatform platform;
  late SElement el;
  setUp(() {
    platform = MockNativeAnimationPlatform();
    el = SElement('div');
  });

  test('immediately returns if animations are not supported', () {
    const unsupported = UnsupportedNativeAnimationPlatform();
    determineLongestAnimation(unsupported, el);
    expect(unsupported.stateOf(el), isNull);
  });

  test('tolerates duration rounding when checking the longest animation event', () {
    // Equivalent to calc(20s / 3) + calc(1s / 7) after CSSOM serialization.
    platform.stateOf(el, create: true)!.longest = LongestAnimation('duplicate-name', null, 6809.527);
    SimpleNativeAnimationEvent end(num duration) => SimpleNativeAnimationEvent('animationend',
        target: el,
        animationName: 'duplicate-name',
        animation: ElementAnimationTiming(duration: duration, delay: 1000 / 7, playbackRate: 1));
    expect(isLongestAnimation(platform, end(20000 / 3), el), isTrue);
    expect(isLongestAnimation(platform, end(10000 / 3), el), isFalse);
  });

  group('with getAnimations() support', () {
    test('finds the longest animation among multiple animations', () {
      platform.elementAnimations[el] = const [
        ElementAnimationTiming(animationName: 'anim-1', duration: 500, delay: 100, playbackRate: 1),
        ElementAnimationTiming(animationName: 'anim-2', duration: 1000, playbackRate: 1),
        ElementAnimationTiming(animationName: 'anim-3', duration: 200, delay: 200, playbackRate: 1),
      ];
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'anim-2', 'propertyName': null, 'duration': 1000});
    });

    test('identifies CSSTransitions vs CSSAnimations', () {
      platform.elementAnimations[el] = const [
        ElementAnimationTiming(transitionProperty: 'opacity', duration: 800, playbackRate: 1),
      ];
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': null, 'propertyName': 'opacity', 'duration': 800});
    });

    test('handles "auto" durations', () {
      platform.elementAnimations[el] = const [
        ElementAnimationTiming(animationName: 'bad-duration', delay: 200, playbackRate: 1),
      ];
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'bad-duration', 'propertyName': null, 'duration': 200});
    });

    test('skips animations with infinite iterations', () {
      platform.elementAnimations[el] = const [
        ElementAnimationTiming(animationName: 'infinite-anim', duration: 1000, iterations: double.infinity),
        ElementAnimationTiming(animationName: 'finite-anim', duration: 500),
      ];
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'finite-anim', 'propertyName': null, 'duration': 500});
    });

    test('ignores animations with a 0 duration', () {
      platform.elementAnimations[el] = const [ElementAnimationTiming(animationName: 'no-duration', duration: 0)];
      determineLongestAnimation(platform, el);
      expect(platform.stateOf(el)?.longest, isNull);
    });

    test('does not overwrite an existing longer animation', () {
      platform.stateOf(el, create: true)!.longest = LongestAnimation('existing-long-anim', null, 2000);
      platform.elementAnimations[el] = const [ElementAnimationTiming(animationName: 'new-shorter-anim', duration: 1000)];
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'existing-long-anim', 'propertyName': null, 'duration': 2000});
    });

    test('accounts for the playback rate', () {
      platform.elementAnimations[el] = const [
        ElementAnimationTiming(animationName: 'mock-anim', duration: 1000, playbackRate: 2),
      ];
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'mock-anim', 'propertyName': null, 'duration': 500});
    });

    test('takes the absolute value of negative playback rates', () {
      platform.elementAnimations[el] = const [
        ElementAnimationTiming(animationName: 'reverse-anim', duration: 1000, playbackRate: -2),
      ];
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'reverse-anim', 'propertyName': null, 'duration': 500});
    });
  });

  group('with getComputedStyle() fallback', () {
    void computed(Map<String, String> values) => platform.computedStyles[el] = values;

    test('computes the longest transition', () {
      computed({
        'transition-property': 'opacity, transform',
        'transition-duration': '0.5s, 800ms',
        'transition-delay': '0s, 0.2s',
        'animation-name': 'none',
        'animation-duration': '0s',
        'animation-delay': '0s',
        'animation-iteration-count': '1',
      });
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': null, 'propertyName': 'transform', 'duration': 1000});
    });

    test('computes the longest animation', () {
      computed({
        'transition-property': 'all',
        'transition-duration': '0s',
        'transition-delay': '0s',
        'animation-name': 'fade, slide',
        'animation-duration': '500ms, 1s',
        'animation-delay': '100ms, 0s',
        'animation-iteration-count': '1, 1',
      });
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'slide', 'propertyName': null, 'duration': 1000});
    });

    test('picks the longest between transition and keyframe animation', () {
      computed({
        'transition-property': 'opacity',
        'transition-duration': '1s',
        'transition-delay': '0s',
        'animation-name': 'fade',
        'animation-duration': '500ms',
        'animation-delay': '0s',
        'animation-iteration-count': '1',
      });
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': null, 'propertyName': 'opacity', 'duration': 1000});
    });

    test('ignores infinite animations', () {
      computed({
        'transition-property': 'all',
        'transition-duration': '0s',
        'transition-delay': '0s',
        'animation-name': 'infinite-spin, slide',
        'animation-duration': '10s, 1s',
        'animation-delay': '0s, 0s',
        'animation-iteration-count': 'infinite, 1',
      });
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'slide', 'propertyName': null, 'duration': 1000});
    });

    test('does not overwrite an existing longer animation', () {
      platform.stateOf(el, create: true)!.longest = LongestAnimation('existing', null, 2000);
      computed({
        'transition-property': 'opacity',
        'transition-duration': '1s',
        'transition-delay': '0s',
        'animation-name': 'none',
        'animation-duration': '0s',
        'animation-delay': '0s',
        'animation-iteration-count': '1',
      });
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'existing', 'propertyName': null, 'duration': 2000});
    });

    test('ignores missing or 0 durations', () {
      computed({
        'transition-property': 'none',
        'transition-duration': '0s',
        'transition-delay': '0s',
        'animation-name': 'none',
        'animation-duration': '0s',
        'animation-delay': '0s',
        'animation-iteration-count': '1',
      });
      determineLongestAnimation(platform, el);
      expect(platform.stateOf(el)?.longest, isNull);
    });

    test('parses ms and missing time units', () {
      computed({
        'transition-property': 'all',
        'transition-duration': '',
        'transition-delay': '',
        'animation-name': 'anim',
        'animation-duration': '200ms',
        'animation-delay': '0s',
        'animation-iteration-count': '1',
      });
      determineLongestAnimation(platform, el);
      expect(_longest(platform, el), {'animationName': 'anim', 'propertyName': null, 'duration': 200});
    });
  });

  test('parseCssTimeUnitsToMs', () {
    expect(parseCssTimeUnitsToMs('0.5s'), 500);
    expect(parseCssTimeUnitsToMs('800ms'), 800);
    expect(parseCssTimeUnitsToMs(''), 0);
    expect(parseCssTimeUnitsToMs(null), 0);
  });
}
