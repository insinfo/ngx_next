// Port of angular/packages/animations/browser/src/dsl/animation_transition_instruction.ts.
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../render/animation_engine_instruction.dart';
import 'animation_timeline_instruction.dart';

/// The result of building a transition of a trigger on an element.
///
/// `fromState`/`toState` are the raw state values (Angular types them as
/// strings, but they are whatever was bound to the trigger).
class AnimationTransitionInstruction implements AnimationEngineInstruction {
  AnimationTransitionInstruction({
    required this.element,
    required this.triggerName,
    required this.isRemovalTransition,
    required this.fromState,
    required this.fromStyles,
    required this.toState,
    required this.toStyles,
    required this.timelines,
    required this.queriedElements,
    required this.preStyleProps,
    required this.postStyleProps,
    required this.totalTime,
    this.errors,
  });

  @override
  AnimationTransitionInstructionType get type => AnimationTransitionInstructionType.transitionAnimation;

  final Object element;
  final String triggerName;
  final bool isRemovalTransition;
  final Object? fromState;
  final StyleDataMap fromStyles;
  final Object? toState;
  final StyleDataMap toStyles;

  /// Replaced by the transition engine with the timelines it keeps.
  List<AnimationTimelineInstruction> timelines;
  final List<Object> queriedElements;
  final Map<Object, Set<String>> preStyleProps;
  final Map<Object, Set<String>> postStyleProps;
  final num totalTime;
  final List<RuntimeError>? errors;
}

AnimationTransitionInstruction createTransitionInstruction(
  Object element,
  String triggerName,
  Object? fromState,
  Object? toState,
  bool isRemovalTransition,
  StyleDataMap fromStyles,
  StyleDataMap toStyles,
  List<AnimationTimelineInstruction> timelines,
  List<Object> queriedElements,
  Map<Object, Set<String>> preStyleProps,
  Map<Object, Set<String>> postStyleProps,
  num totalTime, [
  List<RuntimeError>? errors,
]) {
  return AnimationTransitionInstruction(
    element: element,
    triggerName: triggerName,
    isRemovalTransition: isRemovalTransition,
    fromState: fromState,
    fromStyles: fromStyles,
    toState: toState,
    toStyles: toStyles,
    timelines: timelines,
    queriedElements: queriedElements,
    preStyleProps: preStyleProps,
    postStyleProps: postStyleProps,
    totalTime: totalTime,
    errors: errors,
  );
}
