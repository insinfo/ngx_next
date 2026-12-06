// Port of angular/packages/core/src/animation/longest_animation.ts.
import 'interfaces.dart';
import 'platform.dart';

/// Parses a CSS time value to milliseconds.
num parseCssTimeUnitsToMs(String? value) {
  if (value == null || value.isEmpty) return 0;
  // Some browsers will return it in seconds, whereas others will return
  // milliseconds.
  final multiplier = value.toLowerCase().contains('ms') ? 1 : 1000;
  return _parseFloat(value) * multiplier;
}

/// JS `parseFloat`: the longest numeric prefix, NaN when there is none.
num _parseFloat(String value) {
  final m = RegExp(r'^\s*[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?').firstMatch(value);
  if (m == null) return double.nan;
  return double.parse(m.group(0)!.trim());
}

/// Parses out multiple values from a computed style into a list.
List<String> _parseCssPropertyValue(NativeAnimationPlatform platform, Object element, String name) =>
    [for (final part in platform.computedStyleProperty(element, name).split(',')) part.trim()];

String? _at(List<String> list, int i) => i < list.length ? list[i] : null;

/// Gets the transform transition duration, including the delay, of an
/// element in milliseconds.
LongestAnimation _getLongestComputedTransition(NativeAnimationPlatform platform, Object element) {
  final transitionedProperties = _parseCssPropertyValue(platform, element, 'transition-property');
  final rawDurations = _parseCssPropertyValue(platform, element, 'transition-duration');
  final rawDelays = _parseCssPropertyValue(platform, element, 'transition-delay');
  final longest = LongestAnimation(null, '', 0);
  for (var i = 0; i < transitionedProperties.length; i++) {
    final duration = parseCssTimeUnitsToMs(_at(rawDelays, i)) + parseCssTimeUnitsToMs(_at(rawDurations, i));
    if (duration > longest.duration) {
      longest
        ..propertyName = transitionedProperties[i]
        ..duration = duration;
    }
  }
  return longest;
}

LongestAnimation _getLongestComputedAnimation(NativeAnimationPlatform platform, Object element) {
  final rawNames = _parseCssPropertyValue(platform, element, 'animation-name');
  final rawDelays = _parseCssPropertyValue(platform, element, 'animation-delay');
  final rawDurations = _parseCssPropertyValue(platform, element, 'animation-duration');
  final rawIterationCounts = _parseCssPropertyValue(platform, element, 'animation-iteration-count');
  final longest = LongestAnimation('', null, 0);
  for (var i = 0; i < rawNames.length; i++) {
    final duration = parseCssTimeUnitsToMs(_at(rawDelays, i)) + parseCssTimeUnitsToMs(_at(rawDurations, i));
    final iterationCount = _at(rawIterationCounts, i);
    if (duration > longest.duration && iterationCount != 'infinite') {
      longest
        ..animationName = rawNames[i]
        ..duration = duration;
    }
  }
  return longest;
}

bool _isShorterThanExistingAnimation(LongestAnimation? existing, LongestAnimation longest) =>
    existing != null && existing.duration > longest.duration;

bool _longestExists(LongestAnimation longest) =>
    (longest.animationName != null || longest.propertyName != null) && longest.duration > 0;

/// Gets an animation's total duration, including its delay and playback
/// rate, or null when it has no timing.
num? getAnimationDuration(ElementAnimationTiming? animation) {
  if (animation == null) return null;
  // The duration can be 'auto' (null here) or a number.
  var duration = animation.delay + (animation.duration ?? 0);
  // Account for playback rate if it is set.
  final playbackRate = animation.playbackRate;
  if (playbackRate != null && playbackRate != 0 && playbackRate != 1) {
    duration /= playbackRate.abs();
  }
  return duration;
}

/// Determines the longest animation with computed styles instead of
/// `getAnimations`: safer while style recalculations are in progress, when
/// `getAnimations()` is empty.
void _determineLongestAnimationFromComputedStyles(
    NativeAnimationPlatform platform, Object element, NativeElementAnimationState state) {
  final longestAnimation = _getLongestComputedAnimation(platform, element);
  final longestTransition = _getLongestComputedTransition(platform, element);
  final longest = longestAnimation.duration > longestTransition.duration ? longestAnimation : longestTransition;
  if (_isShorterThanExistingAnimation(state.longest, longest)) return;
  if (_longestExists(longest)) state.longest = longest;
}

/// Multiple animations can be set on an element: determines the one with
/// the longest duration, so elements are not removed when the first
/// animation completes.
void determineLongestAnimation(NativeAnimationPlatform platform, Object element) {
  if (!platform.supported) return;
  final animations = platform.getAnimations(element);
  final state = platform.stateOf(element, create: true)!;
  if (animations.isEmpty) {
    // Fall back to computed styles if getAnimations is empty. This happens
    // when styles are recalculating due to a reflow elsewhere.
    _determineLongestAnimationFromComputedStyles(platform, element, state);
  } else {
    _determineLongestAnimationFromElementAnimations(state, animations);
  }
}

void _determineLongestAnimationFromElementAnimations(
    NativeElementAnimationState state, List<ElementAnimationTiming> animations) {
  var longest = LongestAnimation(null, null, 0);
  for (final animation in animations) {
    if (animation.iterations == double.infinity) continue;
    final duration = getAnimationDuration(animation) ?? 0;
    String? propertyName;
    String? animationName;
    final name = animation.animationName;
    if (name != null && name.isNotEmpty) {
      animationName = name;
    } else {
      // A CSSTransition.
      propertyName = animation.transitionProperty;
    }
    if (duration >= longest.duration) {
      longest = LongestAnimation(animationName, propertyName, duration);
    }
  }
  if (_isShorterThanExistingAnimation(state.longest, longest)) return;
  if (_longestExists(longest)) state.longest = longest;
}

/// The views with leave animations running (Angular tracks LView ids). The
/// styles of destroyed components are kept while it is not empty.
final Set<Object> allLeavingAnimations = <Object>{};
