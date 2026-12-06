// Port of angular/packages/animations/browser/src/dsl/animation_dsl_visitor.ts.
import '../../animation_metadata.dart';

/// Visits [AnimationMetadata] nodes (see `visitDslNode`). Implementations
/// may narrow `context` with `covariant`.
abstract class AnimationDslVisitor {
  Object? visitTrigger(AnimationTriggerMetadata node, Object? context);
  Object? visitState(AnimationStateMetadata node, Object? context);
  Object? visitTransition(AnimationTransitionMetadata node, Object? context);
  Object? visitSequence(AnimationSequenceMetadata node, Object? context);
  Object? visitGroup(AnimationGroupMetadata node, Object? context);
  Object? visitAnimate(AnimationAnimateMetadata node, Object? context);
  Object? visitStyle(AnimationStyleMetadata node, Object? context);
  Object? visitKeyframes(AnimationKeyframesSequenceMetadata node, Object? context);
  Object? visitReference(AnimationReferenceMetadata node, Object? context);
  Object? visitAnimateChild(AnimationAnimateChildMetadata node, Object? context);
  Object? visitAnimateRef(AnimationAnimateRefMetadata node, Object? context);
  Object? visitQuery(AnimationQueryMetadata node, Object? context);
  Object? visitStagger(AnimationStaggerMetadata node, Object? context);
}
