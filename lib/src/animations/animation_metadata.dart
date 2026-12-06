// Port of angular/packages/animations/src/animation_metadata.ts (and the
// `ɵPRE_STYLE` constant of src/private_export.ts).
//
// Dart design: animation definitions must be usable inside
// `@Component(animations: [...])` annotations, which Dart requires to be
// constant expressions. Angular's DSL builder functions (`trigger()`,
// `state()`, `style()`, `animate()`, ...) therefore become *lowercase const
// classes* (like dart:core's `pragma`) extending the matching metadata class,
// so that user code reads exactly like Angular:
//
// ```dart
// trigger('openClose', [
//   state('open', style({'height': '200px'})),
//   transition('open => closed', [animate('1s')]),
// ])
// ```
//
// works both in a const context and at runtime. Metadata objects are
// immutable: wherever Angular mutates or copies them, the animation engine
// copies into internal mutable structures instead.
//
// Angular's metadata interfaces are plain object literals discriminated by
// `type`; here they are classes whose [AnimationMetadata.type] getter returns
// the matching [AnimationMetadataType].
// ignore_for_file: camel_case_types

/// Represents a set of CSS styles for use in an animation style as a generic
/// (Angular's `ɵStyleData`, values are `String` or `num`).
typedef StyleData = Map<String, Object>;

/// Represents a set of CSS styles for use in an animation style
/// (Angular's `ɵStyleDataMap`, values are `String` or `num`).
typedef StyleDataMap = Map<String, Object>;

/// Value of a `style()` property that is computed before the animation
/// starts (Angular's `ɵPRE_STYLE`).
const String PRE_STYLE = '!';

/// Specifies automatic styling: the style is computed at the end of the
/// animation (or the start, for leaving elements) from the element.
const String AUTO_STYLE = '*';

/// A function that determines whether a transition matches a change of state
/// (the function form of `transition()`'s `stateChangeExpr`).
///
/// `fromState`/`toState` are the raw state values (any object). Matchers used
/// in const metadata must be top-level or static function tear-offs.
typedef TransitionMatcherFn = bool Function(
    Object? fromState, Object? toState, Object? element, Map<String, Object?> params);

/// Encapsulates an animation timing: duration, delay and easing
/// (Angular's `AnimateTimings` object literal type).
class AnimateTimings {
  const AnimateTimings({required this.duration, required this.delay, this.easing});

  /// The full duration of an animation step, in milliseconds.
  final num duration;

  /// The delay in applying an animation step, in milliseconds.
  final num delay;

  /// An easing style that controls how an animation step accelerates and
  /// decelerates during its run time.
  final String? easing;

  @override
  String toString() => 'AnimateTimings(duration: $duration, delay: $delay, easing: $easing)';
}

/// Options that control animation styling and timing.
///
/// [delay] is a `num` (milliseconds) or a timing string (`'1s'`); [params]
/// are the default values of the `{{ name }}` substitutions.
class AnimationOptions {
  const AnimationOptions({this.delay, this.params});

  /// Sets a time-delay for initiating an animation action.
  final Object? delay;

  /// A set of developer-defined parameters that modify styling and timing
  /// when an animation action starts.
  final Map<String, Object?>? params;
}

/// Adds duration options to control animation styling and timing for a child
/// animation.
class AnimateChildOptions extends AnimationOptions {
  const AnimateChildOptions({super.delay, super.params, this.duration});

  /// `num` (milliseconds) or a timing string.
  final Object? duration;
}

/// Additional options for `query()`.
class AnimationQueryOptions extends AnimationOptions {
  const AnimationQueryOptions({super.delay, super.params, this.optional, this.limit});

  /// True if this query is optional, false if it is required. Default is
  /// false: a required query throws an error if no elements are retrieved.
  final bool? optional;

  /// A maximum total number of results to return from the query. If
  /// negative, results are limited from the end of the query list towards
  /// the beginning. By default, results are not limited.
  final int? limit;
}

/// Constants for the categories of parameters that can be defined for
/// animations. Same order as Angular's numeric values (State = 0 ...
/// Stagger = 12).
enum AnimationMetadataType {
  state,
  transition,
  sequence,
  group,
  animate,
  keyframes,
  style,
  trigger,
  reference,
  animateChild,
  animateRef,
  query,
  stagger,
}

/// Base of all animation DSL nodes.
abstract class AnimationMetadata {
  const AnimationMetadata();

  AnimationMetadataType get type;
}

/// Contains an animation trigger. Instantiated and returned by [trigger].
class AnimationTriggerMetadata extends AnimationMetadata {
  const AnimationTriggerMetadata(this.name, this.definitions, [this.options]);

  /// The trigger name, used to associate it with an element. Unique within
  /// the component.
  final String name;

  /// An animation definition object, containing an array of state and
  /// transition declarations.
  final List<AnimationMetadata> definitions;

  /// An options object containing a delay and developer-defined parameters
  /// that provide styling defaults and can be overridden on invocation.
  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.trigger;
}

/// Encapsulates an animation state by associating a state name with a set of
/// CSS styles. Instantiated and returned by [state].
class AnimationStateMetadata extends AnimationMetadata {
  const AnimationStateMetadata(this.name, this.styles, [this.options]);

  /// The state name, unique within the component. Several states may share
  /// the styles with a comma-separated list (`'on, off'`).
  final String name;

  /// A CSS style or set of styles associated with this state.
  final AnimationStyleMetadata styles;

  /// An options object containing developer-defined parameters that provide
  /// styling defaults and can be overridden on invocation (only `params` is
  /// used).
  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.state;
}

/// Encapsulates an animation transition. Instantiated and returned by
/// [transition].
class AnimationTransitionMetadata extends AnimationMetadata {
  const AnimationTransitionMetadata(this.expr, this.animation, [this.options]);

  /// An expression that describes a state change: a `String`
  /// (`'open => closed'`, `':enter'`, ...) or a [TransitionMatcherFn].
  final Object expr;

  /// One or more animation objects to which this transition applies: an
  /// [AnimationMetadata] or a `List<AnimationMetadata>`.
  final Object animation;

  /// An options object containing a delay and developer-defined parameters
  /// that provide styling defaults and can be overridden on invocation.
  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.transition;
}

/// Encapsulates a reusable animation, which is a collection of individual
/// animation steps. Instantiated and returned by [animation].
class AnimationReferenceMetadata extends AnimationMetadata {
  const AnimationReferenceMetadata(this.animation, [this.options]);

  /// One or more animation step objects: an [AnimationMetadata] or a
  /// `List<AnimationMetadata>`.
  final Object animation;

  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.reference;
}

/// Encapsulates an animation query. Instantiated and returned by [query].
class AnimationQueryMetadata extends AnimationMetadata {
  const AnimationQueryMetadata(this.selector, this.animation, [this.options]);

  /// The CSS selector for this query.
  final String selector;

  /// One or more animation step objects: an [AnimationMetadata] or a
  /// `List<AnimationMetadata>`.
  final Object animation;

  /// A query options object.
  final AnimationQueryOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.query;
}

/// Encapsulates a keyframes sequence. Instantiated and returned by
/// [keyframes].
class AnimationKeyframesSequenceMetadata extends AnimationMetadata {
  const AnimationKeyframesSequenceMetadata(this.steps);

  /// An array of animation styles.
  final List<AnimationStyleMetadata> steps;

  @override
  AnimationMetadataType get type => AnimationMetadataType.keyframes;
}

/// Encapsulates an animation style. Instantiated and returned by [style].
class AnimationStyleMetadata extends AnimationMetadata {
  const AnimationStyleMetadata(this.styles, [this.offset]);

  /// A set of CSS style properties: [AUTO_STYLE] (`'*'`), a
  /// `Map<String, Object>` (values `String` or `num`), or a `List` of those.
  final Object styles;

  /// A CSS offset styling property (only set when building metadata
  /// directly; `style()` leaves it null and keyframes read the `offset` key
  /// of the style map, as Angular does).
  final num? offset;

  @override
  AnimationMetadataType get type => AnimationMetadataType.style;
}

/// Encapsulates an animation step. Instantiated and returned by [animate].
class AnimationAnimateMetadata extends AnimationMetadata {
  const AnimationAnimateMetadata(this.timings, [this.styles]);

  /// The timing data for the step: a timing string (`'1s 100ms ease-out'`),
  /// a `num` of milliseconds or an [AnimateTimings].
  final Object timings;

  /// A set of styles used in the step: an [AnimationStyleMetadata], an
  /// [AnimationKeyframesSequenceMetadata] or null.
  final AnimationMetadata? styles;

  @override
  AnimationMetadataType get type => AnimationMetadataType.animate;
}

/// Encapsulates a child animation, that can be run explicitly when the
/// parent is run. Instantiated and returned by [animateChild].
class AnimationAnimateChildMetadata extends AnimationMetadata {
  const AnimationAnimateChildMetadata([this.options]);

  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.animateChild;
}

/// Encapsulates a reusable animation. Instantiated and returned by
/// [useAnimation].
class AnimationAnimateRefMetadata extends AnimationMetadata {
  const AnimationAnimateRefMetadata(this.animation, [this.options]);

  /// An animation reference object.
  final AnimationReferenceMetadata animation;

  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.animateRef;
}

/// Encapsulates an animation sequence. Instantiated and returned by
/// [sequence].
class AnimationSequenceMetadata extends AnimationMetadata {
  const AnimationSequenceMetadata(this.steps, [this.options]);

  /// An array of animation step objects.
  final List<AnimationMetadata> steps;

  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.sequence;
}

/// Encapsulates an animation group. Instantiated and returned by [group].
class AnimationGroupMetadata extends AnimationMetadata {
  const AnimationGroupMetadata(this.steps, [this.options]);

  /// One or more animation or style steps that form this group.
  final List<AnimationMetadata> steps;

  final AnimationOptions? options;

  @override
  AnimationMetadataType get type => AnimationMetadataType.group;
}

/// Encapsulates parameters for staggering the start times of a set of
/// animation steps. Instantiated and returned by [stagger].
class AnimationStaggerMetadata extends AnimationMetadata {
  const AnimationStaggerMetadata(this.timings, this.animation);

  /// The timing data for the steps: a timing string or a `num`.
  final Object timings;

  /// One or more animation steps: an [AnimationMetadata] or a
  /// `List<AnimationMetadata>`.
  final Object animation;

  @override
  AnimationMetadataType get type => AnimationMetadataType.stagger;
}

// ---------------------------------------------------------------------------
// DSL builders (Angular's functions, as const classes).
// ---------------------------------------------------------------------------

/// Creates a named animation trigger, containing a list of [state] and
/// [transition] entries to be evaluated when the expression bound to the
/// trigger changes (`[@name]="expression"` in a template).
class trigger extends AnimationTriggerMetadata {
  const trigger(String name, List<AnimationMetadata> definitions) : super(name, definitions, const AnimationOptions());
}

/// Defines an animation step that combines styling information with timing
/// information.
///
/// [timings] is a `num` of milliseconds or a string `'duration delay
/// easing'` (`'1s'`, `'100ms 0.5s ease-out'`, ...); [styles] is a [style] or
/// a [keyframes] call (null: animate to the destination state's styles).
class animate extends AnimationAnimateMetadata {
  const animate(Object timings, [AnimationMetadata? styles]) : super(timings, styles);
}

/// Defines a list of animation steps to be run in parallel.
class group extends AnimationGroupMetadata {
  const group(List<AnimationMetadata> steps, [AnimationOptions? options]) : super(steps, options);
}

/// Defines a list of animation steps to be run sequentially, one by one.
class sequence extends AnimationSequenceMetadata {
  const sequence(List<AnimationMetadata> steps, [AnimationOptions? options]) : super(steps, options);
}

/// Declares a key/value object containing CSS properties/styles that can
/// then be used for an animation [state], within an animation [sequence], or
/// as styling data for calls to [animate] and [keyframes].
///
/// [tokens] is `'*'` ([AUTO_STYLE]), a `Map<String, Object>` of styles
/// (values `String` or `num`) or a `List` of those.
class style extends AnimationStyleMetadata {
  const style(Object tokens) : super(tokens);
}

/// Declares an animation state within a trigger attached to an element.
class state extends AnimationStateMetadata {
  const state(String name, AnimationStyleMetadata styles, [AnimationOptions? options]) : super(name, styles, options);
}

/// Defines a set of animation styles, associating each style with an
/// optional `offset` value (in the style map).
class keyframes extends AnimationKeyframesSequenceMetadata {
  const keyframes(List<AnimationStyleMetadata> steps) : super(steps);
}

/// Declares an animation transition which is played when a certain
/// specified condition is met.
///
/// [stateChangeExpr] is a `String` (`'a => b'`, `'a <=> b'`, `'* => *'`,
/// `':enter'`, `':leave'`, `':increment'`, `':decrement'`, comma-separated
/// lists of those) or a [TransitionMatcherFn]; [steps] is an
/// [AnimationMetadata] or a `List<AnimationMetadata>`.
class transition extends AnimationTransitionMetadata {
  const transition(Object stateChangeExpr, Object steps, [AnimationOptions? options])
      : super(stateChangeExpr, steps, options);
}

/// Produces a reusable animation that can be invoked in another animation or
/// sequence, by calling the [useAnimation] function.
class animation extends AnimationReferenceMetadata {
  const animation(Object steps, [AnimationOptions? options]) : super(steps, options);
}

/// Executes a queried inner animation element within an animation sequence.
class animateChild extends AnimationAnimateChildMetadata {
  const animateChild([AnimateChildOptions? options]) : super(options);
}

/// Starts a reusable animation that is created using the [animation]
/// function.
class useAnimation extends AnimationAnimateRefMetadata {
  const useAnimation(AnimationReferenceMetadata animation, [AnimationOptions? options]) : super(animation, options);
}

/// Finds one or more inner elements within the current element that is
/// being animated within a sequence. Use with [animate].
///
/// Selector tokens: `query(':enter')`/`query(':leave')`,
/// `query(':animating')`, `query('@triggerName')`, `query('@*')`,
/// `query(':self')`, combined with regular CSS selectors.
class query extends AnimationQueryMetadata {
  const query(String selector, Object animation, [AnimationQueryOptions? options])
      : super(selector, animation, options);
}

/// Use within an animation [query] call to issue a timing gap after each
/// queried item is animated.
class stagger extends AnimationStaggerMetadata {
  const stagger(Object timings, Object animation) : super(timings, animation);
}
