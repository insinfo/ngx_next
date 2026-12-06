// Port of angular/packages/animations/browser/src/dsl/animation_ast.ts.
//
// Angular's AST nodes are object literals; here they are classes. Fields that
// Angular mutates after construction (`StyleAst.offset`/`isEmptyStep`,
// `TimingAst.duration`) are mutable. `options` is the normalized, mutable
// copy of the metadata options ([MutableAnimationOptions]) or null.
import '../../animation_metadata.dart';
import '../util.dart' show MutableAnimationOptions;

/// Visits [Ast] nodes (see `visitDslNode`). Implementations may narrow
/// `context` with `covariant`.
abstract class AstVisitor {
  Object? visitTrigger(TriggerAst ast, Object? context);
  Object? visitState(StateAst ast, Object? context);
  Object? visitTransition(TransitionAst ast, Object? context);
  Object? visitSequence(SequenceAst ast, Object? context);
  Object? visitGroup(GroupAst ast, Object? context);
  Object? visitAnimate(AnimateAst ast, Object? context);
  Object? visitStyle(StyleAst ast, Object? context);
  Object? visitKeyframes(KeyframesAst ast, Object? context);
  Object? visitReference(ReferenceAst ast, Object? context);
  Object? visitAnimateChild(AnimateChildAst ast, Object? context);
  Object? visitAnimateRef(AnimateRefAst ast, Object? context);
  Object? visitQuery(QueryAst ast, Object? context);
  Object? visitStagger(StaggerAst ast, Object? context);
}

/// Angular's `Ast<T extends AnimationMetadataType>`.
abstract class Ast {
  Ast(this.options);

  AnimationMetadataType get type;

  final MutableAnimationOptions? options;
}

class TriggerAst extends Ast {
  TriggerAst({
    required this.name,
    required this.states,
    required this.transitions,
    required this.queryCount,
    required this.depCount,
    MutableAnimationOptions? options,
  }) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.trigger;

  final String name;
  final List<StateAst> states;
  final List<TransitionAst> transitions;
  final int queryCount;
  final int depCount;
}

class StateAst extends Ast {
  StateAst({required this.name, required this.style, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.state;

  final String name;
  final StyleAst style;
}

class TransitionAst extends Ast {
  TransitionAst({
    required this.matchers,
    required this.animation,
    required this.queryCount,
    required this.depCount,
    MutableAnimationOptions? options,
  }) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.transition;

  final List<TransitionMatcherFn> matchers;
  final Ast animation;
  final int queryCount;
  final int depCount;
}

class SequenceAst extends Ast {
  SequenceAst({required this.steps, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.sequence;

  final List<Ast> steps;
}

class GroupAst extends Ast {
  GroupAst({required this.steps, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.group;

  final List<Ast> steps;
}

class AnimateAst extends Ast {
  AnimateAst({required this.timings, required this.style, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.animate;

  final TimingAst timings;

  /// A [StyleAst] or a [KeyframesAst].
  final Ast style;
}

class StyleAst extends Ast {
  StyleAst({
    required this.styles,
    required this.easing,
    required this.offset,
    required this.containsDynamicStyles,
    MutableAnimationOptions? options,
  }) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.style;

  /// [StyleDataMap]s and `'*'` ([AUTO_STYLE]) tokens.
  final List<Object> styles;
  final String? easing;
  num? offset;
  final bool containsDynamicStyles;

  /// Null until `visitAnimate` sets it (Angular's optional property).
  bool? isEmptyStep;
}

class KeyframesAst extends Ast {
  KeyframesAst({required this.styles, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.keyframes;

  final List<StyleAst> styles;
}

class ReferenceAst extends Ast {
  ReferenceAst({required this.animation, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.reference;

  final Ast animation;
}

class AnimateChildAst extends Ast {
  AnimateChildAst({MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.animateChild;
}

class AnimateRefAst extends Ast {
  AnimateRefAst({required this.animation, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.animateRef;

  final ReferenceAst animation;
}

class QueryAst extends Ast {
  QueryAst({
    required this.selector,
    required this.limit,
    required this.optional,
    required this.includeSelf,
    required this.animation,
    required this.originalSelector,
    MutableAnimationOptions? options,
  }) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.query;

  final String selector;
  final int limit;
  final bool optional;
  final bool includeSelf;
  final Ast animation;
  final String originalSelector;
}

class StaggerAst extends Ast {
  StaggerAst({required this.timings, required this.animation, MutableAnimationOptions? options}) : super(options);

  @override
  AnimationMetadataType get type => AnimationMetadataType.stagger;

  final AnimateTimings timings;
  final Ast animation;
}

class TimingAst {
  TimingAst(this.duration, this.delay, this.easing);

  num duration;
  num delay;
  String? easing;

  /// Whether the timing has `{{ param }}` substitutions resolved when the
  /// timeline is built ([DynamicTimingAst]).
  bool get dynamic => false;
}

class DynamicTimingAst extends TimingAst {
  DynamicTimingAst(this.strValue) : super(0, 0, '');

  final String strValue;

  @override
  bool get dynamic => true;
}
