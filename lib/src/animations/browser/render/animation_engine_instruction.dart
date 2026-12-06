// Port of angular/packages/animations/browser/src/render/animation_engine_instruction.ts.

enum AnimationTransitionInstructionType {
  transitionAnimation,
  timelineAnimation,
}

abstract class AnimationEngineInstruction {
  AnimationTransitionInstructionType get type;
}
