// Port of angular/packages/animations/browser/src/dsl/animation_timeline_instruction.ts.
import '../../animation_metadata.dart';
import '../render/animation_engine_instruction.dart';

/// The keyframes of one element built from an animation (one player).
class AnimationTimelineInstruction implements AnimationEngineInstruction {
  AnimationTimelineInstruction({
    required this.element,
    required this.keyframes,
    required this.preStyleProps,
    required this.postStyleProps,
    required this.duration,
    required this.delay,
    required this.totalTime,
    required this.easing,
    required this.subTimeline,
    this.stretchStartingKeyframe = false,
  });

  @override
  AnimationTransitionInstructionType get type => AnimationTransitionInstructionType.timelineAnimation;

  final Object element;
  final List<StyleDataMap> keyframes;
  final List<String> preStyleProps;
  final List<String> postStyleProps;
  final num duration;
  final num delay;
  final num totalTime;
  final String? easing;

  /// Set by the transition engine for sub timelines of queried children
  /// (Angular's optional property; `false` when unset).
  bool stretchStartingKeyframe;
  final bool subTimeline;
}

AnimationTimelineInstruction createTimelineInstruction(
  Object element,
  List<StyleDataMap> keyframes,
  List<String> preStyleProps,
  List<String> postStyleProps,
  num duration,
  num delay, [
  String? easing,
  bool subTimeline = false,
]) {
  return AnimationTimelineInstruction(
    element: element,
    keyframes: keyframes,
    preStyleProps: preStyleProps,
    postStyleProps: postStyleProps,
    duration: duration,
    delay: delay,
    totalTime: duration + delay,
    easing: easing,
    subTimeline: subTimeline,
  );
}
