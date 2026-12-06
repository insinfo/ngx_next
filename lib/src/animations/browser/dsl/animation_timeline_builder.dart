// Port of angular/packages/animations/browser/src/dsl/animation_timeline_builder.ts.
import 'dart:math' as math;

import '../../../common/util/js.dart' show jsRound, jsTruthy;
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../error_helpers.dart';
import '../render/animation_driver.dart';
import '../util.dart';
import 'animation_ast.dart';
import 'animation_timeline_instruction.dart';
import 'element_instruction_map.dart';

const int _oneFrameInMilliseconds = 1;
const String _enterToken = ':enter';
const String _leaveToken = ':leave';

/*
 * The code within this file aims to generate web-animations-compatible keyframes from Angular's
 * animation DSL code.
 *
 * The code below will be converted from:
 *
 * ```
 * sequence([
 *   style({ opacity: 0 }),
 *   animate(1000, style({ opacity: 0 }))
 * ])
 * ```
 *
 * To:
 * ```
 * keyframes = [{ opacity: 0, offset: 0 }, { opacity: 1, offset: 1 }]
 * duration = 1000
 * delay = 0
 * easing = ''
 * ```
 *
 * For this operation to cover the combination of animation verbs (style, animate, group, etc...) a
 * combination of AST traversal and merge-sort-like algorithms are used.
 *
 * [AST Traversal]
 * Each of the animation verbs, when executed, will return an string-map object representing what
 * type of action it is (style, animate, group, etc...) and the data associated with it. This means
 * that when functional composition mix of these functions is evaluated (like in the example above)
 * then it will end up producing a tree of objects representing the animation itself.
 *
 * When this animation object tree is processed by the visitor code below it will visit each of the
 * verb statements within the visitor. And during each visit it will build the context of the
 * animation keyframes by interacting with the `TimelineBuilder`.
 *
 * [TimelineBuilder]
 * This class is responsible for tracking the styles and building a series of keyframe objects for a
 * timeline between a start and end time. The builder starts off with an initial timeline and each
 * time the AST comes across a `group()`, `keyframes()` or a combination of the two within a
 * `sequence()` then it will generate a sub timeline for each step as well as a new one after
 * they are complete.
 *
 * As the AST is traversed, the timing state on each of the timelines will be incremented. If a sub
 * timeline was created (based on one of the cases above) then the parent timeline will attempt to
 * merge the styles used within the sub timelines into itself (only with group() this will happen).
 * This happens with a merge operation (much like how the merge works in mergeSort) and it will only
 * copy the most recently used styles from the sub timelines into the parent timeline. This ensures
 * that if the styles are used later on in another phase of the animation then they will be the most
 * up-to-date values.
 *
 * [How Missing Styles Are Updated]
 * Each timeline has a `backFill` property which is responsible for filling in new styles into
 * already processed keyframes if a new style shows up later within the animation sequence.
 *
 * ```
 * sequence([
 *   style({ width: 0 }),
 *   animate(1000, style({ width: 100 })),
 *   animate(1000, style({ width: 200 })),
 *   animate(1000, style({ width: 300 }))
 *   animate(1000, style({ width: 400, height: 400 })) // notice how `height` doesn't exist anywhere
 * else
 * ])
 * ```
 *
 * What is happening here is that the `height` value is added later in the sequence, but is missing
 * from all previous animation steps. Therefore when a keyframe is created it would also be missing
 * from all previous keyframes up until where it is first used. For the timeline keyframe generation
 * to properly fill in the style it will place the previous value (the value from the parent
 * timeline) or a default value of `*` into the backFill map.
 *
 * When a sub-timeline is created it will have its own backFill property. This is done so that
 * styles present within the sub-timeline do not accidentally seep into the previous/future timeline
 * keyframes
 *
 * [Validation]
 * The code in this file is not responsible for validation. That functionality happens with within
 * the `AnimationValidatorVisitor` code.
 */

/// Builds the timeline instructions (one per animated element/phase) of
/// [ast] on [rootElement].
List<AnimationTimelineInstruction> buildAnimationTimelines(
  AnimationDriver driver,
  Object rootElement,
  Ast ast,
  String enterClassName,
  String leaveClassName,
  StyleDataMap? startingStyles,
  StyleDataMap? finalStyles,
  AnimationOptions options, [
  ElementInstructionMap? subInstructions,
  List<RuntimeError>? errors,
]) {
  return AnimationTimelineBuilderVisitor().buildKeyframes(
    driver,
    rootElement,
    ast,
    enterClassName,
    leaveClassName,
    startingStyles ?? <String, Object>{},
    finalStyles ?? <String, Object>{},
    options,
    subInstructions,
    errors ?? <RuntimeError>[],
  );
}

class AnimationTimelineBuilderVisitor implements AstVisitor {
  List<AnimationTimelineInstruction> buildKeyframes(
    AnimationDriver driver,
    Object rootElement,
    Ast ast,
    String enterClassName,
    String leaveClassName,
    StyleDataMap startingStyles,
    StyleDataMap finalStyles,
    AnimationOptions options, [
    ElementInstructionMap? subInstructions,
    List<RuntimeError>? errors,
  ]) {
    subInstructions ??= ElementInstructionMap();
    errors ??= <RuntimeError>[];
    final context = AnimationTimelineContext(
      driver,
      rootElement,
      subInstructions,
      enterClassName,
      leaveClassName,
      errors,
      <TimelineBuilder>[],
    );
    // Angular assigns (and later mutates, params included) the given options
    // object itself; immutable options are copied first (their params map
    // may be const).
    final MutableAnimationOptions contextOptions;
    if (options is MutableAnimationOptions) {
      contextOptions = options;
    } else {
      contextOptions = MutableAnimationOptions.from(options);
      final params = options.params;
      if (params != null) contextOptions.params = Map<String, Object?>.of(params);
    }
    context.options = contextOptions;
    final num delay = jsTruthy(options.delay) ? resolveTimingValue(options.delay!) : 0;
    context.currentTimeline.delayNextStep(delay);
    context.currentTimeline.setStyles([startingStyles], null, context.errors, contextOptions);

    visitDslNode(this, ast, context);

    // this checks to see if an actual animation happened
    final timelines = context.timelines.where((timeline) => timeline.containsAnimation()).toList();

    // note: we just want to apply the final styles for the rootElement, so we do not
    //       just apply the styles to the last timeline but the last timeline which
    //       element is the root one (basically `*`-styles are replaced with the actual
    //       state style values only for the root element)
    if (timelines.isNotEmpty && finalStyles.isNotEmpty) {
      TimelineBuilder? lastRootTimeline;
      for (var i = timelines.length - 1; i >= 0; i--) {
        final timeline = timelines[i];
        if (driver.dom.isSameNode(timeline.element, rootElement)) {
          lastRootTimeline = timeline;
          break;
        }
      }
      if (lastRootTimeline != null && !lastRootTimeline.allowOnlyTimelineStyles()) {
        lastRootTimeline.setStyles([finalStyles], null, context.errors, contextOptions);
      }
    }
    return timelines.isNotEmpty
        ? [for (final timeline in timelines) timeline.buildKeyframes()]
        : [createTimelineInstruction(rootElement, [], [], [], 0, delay, '', false)];
  }

  @override
  Object? visitTrigger(TriggerAst ast, covariant AnimationTimelineContext context) {
    // these values are not visited in this AST
    return null;
  }

  @override
  Object? visitState(StateAst ast, covariant AnimationTimelineContext context) {
    // these values are not visited in this AST
    return null;
  }

  @override
  Object? visitTransition(TransitionAst ast, covariant AnimationTimelineContext context) {
    // these values are not visited in this AST
    return null;
  }

  @override
  Object? visitAnimateChild(AnimateChildAst ast, covariant AnimationTimelineContext context) {
    // Note: Angular's `get()` always returns an array (truthy), so this
    // branch always runs.
    final elementInstructions = context.subInstructions.get(context.element);
    final innerContext = context.createSubContext(ast.options);
    final startTime = context.currentTimeline.currentTime;
    final endTime = _visitSubInstructions(elementInstructions, innerContext, innerContext.options);
    if (startTime != endTime) {
      // we do this on the upper context because we created a sub context for
      // the sub child animations
      context.transformIntoNewTimeline(endTime);
    }
    context.previousNode = ast;
    return null;
  }

  @override
  Object? visitAnimateRef(AnimateRefAst ast, covariant AnimationTimelineContext context) {
    final innerContext = context.createSubContext(ast.options);
    innerContext.transformIntoNewTimeline();
    _applyAnimationRefDelays([ast.options, ast.animation.options], context, innerContext);
    visitReference(ast.animation, innerContext);
    context.transformIntoNewTimeline(innerContext.currentTimeline.currentTime);
    context.previousNode = ast;
    return null;
  }

  void _applyAnimationRefDelays(List<AnimationOptions?> animationsRefsOptions, AnimationTimelineContext context,
      AnimationTimelineContext innerContext) {
    for (final animationRefOptions in animationsRefsOptions) {
      final animationDelay = animationRefOptions?.delay;
      if (jsTruthy(animationDelay)) {
        final animationDelayValue = animationDelay is num
            ? animationDelay
            : resolveTimingValue(interpolateParams(
                animationDelay, animationRefOptions?.params ?? const <String, Object?>{}, context.errors)!);
        innerContext.delayNextStep(animationDelayValue);
      }
    }
  }

  num _visitSubInstructions(
      List<AnimationTimelineInstruction> instructions, AnimationTimelineContext context, AnimationOptions options) {
    final startTime = context.currentTimeline.currentTime;
    var furthestTime = startTime;

    // this is a special-case for when a user wants to skip a sub
    // animation from being fired entirely.
    final optionsDuration0 = optionsDuration(options);
    final duration = optionsDuration0 != null ? resolveTimingValue(optionsDuration0) : null;
    final delay = options.delay != null ? resolveTimingValue(options.delay!) : null;
    if (duration != 0) {
      for (final instruction in instructions) {
        final instructionTimings = context.appendInstructionToTimeline(instruction, duration, delay);
        furthestTime = math.max(furthestTime, instructionTimings.duration + instructionTimings.delay);
      }
    }

    return furthestTime;
  }

  @override
  Object? visitReference(ReferenceAst ast, covariant AnimationTimelineContext context) {
    context.updateOptions(ast.options, true);
    visitDslNode(this, ast.animation, context);
    context.previousNode = ast;
    return null;
  }

  @override
  Object? visitSequence(SequenceAst ast, covariant AnimationTimelineContext context) {
    final subContextCount = context.subContextCount;
    var ctx = context;
    final options = ast.options;

    if (options != null && (jsTruthy(options.params) || jsTruthy(options.delay))) {
      ctx = context.createSubContext(options);
      ctx.transformIntoNewTimeline();

      if (options.delay != null) {
        if (ctx.previousNode?.type == AnimationMetadataType.style) {
          ctx.currentTimeline.snapshotCurrentStyles();
          ctx.previousNode = null;
        }

        final delay = resolveTimingValue(options.delay!);
        ctx.delayNextStep(delay);
      }
    }

    if (ast.steps.isNotEmpty) {
      for (final s in ast.steps) {
        visitDslNode(this, s, ctx);
      }

      // this is here just in case the inner steps only contain or end with a style() call
      ctx.currentTimeline.applyStylesToKeyframe();

      // this means that some animation function within the sequence
      // ended up creating a sub timeline (which means the current
      // timeline cannot overlap with the contents of the sequence)
      if (ctx.subContextCount > subContextCount) {
        ctx.transformIntoNewTimeline();
      }
    }

    context.previousNode = ast;
    return null;
  }

  @override
  Object? visitGroup(GroupAst ast, covariant AnimationTimelineContext context) {
    final innerTimelines = <TimelineBuilder>[];
    var furthestTime = context.currentTimeline.currentTime;
    final options = ast.options;
    final num delay = options != null && jsTruthy(options.delay) ? resolveTimingValue(options.delay!) : 0;

    for (final s in ast.steps) {
      final innerContext = context.createSubContext(options);
      if (delay != 0) {
        innerContext.delayNextStep(delay);
      }

      visitDslNode(this, s, innerContext);
      furthestTime = math.max(furthestTime, innerContext.currentTimeline.currentTime);
      innerTimelines.add(innerContext.currentTimeline);
    }

    // this operation is run after the AST loop because otherwise
    // if the parent timeline's collected styles were updated then
    // it would pass in invalid data into the new-to-be forked items
    for (final timeline in innerTimelines) {
      context.currentTimeline.mergeTimelineCollectedStyles(timeline);
    }
    context.transformIntoNewTimeline(furthestTime);
    context.previousNode = ast;
    return null;
  }

  AnimateTimings _visitTiming(TimingAst ast, AnimationTimelineContext context) {
    if (ast is DynamicTimingAst) {
      final strValue = ast.strValue;
      final params = context.params;
      final timingValue = params != null ? interpolateParams(strValue, params, context.errors)! : strValue;
      return resolveTiming(timingValue, context.errors);
    } else {
      return AnimateTimings(duration: ast.duration, delay: ast.delay, easing: ast.easing);
    }
  }

  @override
  Object? visitAnimate(AnimateAst ast, covariant AnimationTimelineContext context) {
    final timings = context.currentAnimateTimings = _visitTiming(ast.timings, context);
    final timeline = context.currentTimeline;
    if (timings.delay != 0) {
      context.incrementTime(timings.delay);
      timeline.snapshotCurrentStyles();
    }

    final style = ast.style;
    if (style.type == AnimationMetadataType.keyframes) {
      visitKeyframes(style as KeyframesAst, context);
    } else {
      context.incrementTime(timings.duration);
      visitStyle(style as StyleAst, context);
      timeline.applyStylesToKeyframe();
    }

    context.currentAnimateTimings = null;
    context.previousNode = ast;
    return null;
  }

  @override
  Object? visitStyle(StyleAst ast, covariant AnimationTimelineContext context) {
    final timeline = context.currentTimeline;
    final timings = context.currentAnimateTimings;

    // this is a special case for when a style() call
    // directly follows  an animate() call (but not inside of an animate() call)
    if (timings == null && timeline.hasCurrentStyleProperties()) {
      timeline.forwardFrame();
    }

    final timingsEasing = timings?.easing;
    final easing = timingsEasing != null && timingsEasing.isNotEmpty ? timingsEasing : ast.easing;
    if (ast.isEmptyStep ?? false) {
      timeline.applyEmptyStep(easing);
    } else {
      timeline.setStyles(ast.styles, easing, context.errors, context.options);
    }

    context.previousNode = ast;
    return null;
  }

  @override
  Object? visitKeyframes(KeyframesAst ast, covariant AnimationTimelineContext context) {
    final currentAnimateTimings = context.currentAnimateTimings!;
    final startTime = context.currentTimeline.duration;
    final duration = currentAnimateTimings.duration;
    final innerContext = context.createSubContext();
    final innerTimeline = innerContext.currentTimeline;
    innerTimeline.easing = currentAnimateTimings.easing;

    for (final step in ast.styles) {
      final num offset = step.offset ?? 0;
      innerTimeline.forwardTime(offset * duration);
      innerTimeline.setStyles(step.styles, step.easing, context.errors, context.options);
      innerTimeline.applyStylesToKeyframe();
    }

    // this will ensure that the parent timeline gets all the styles from
    // the child even if the new timeline below is not used
    context.currentTimeline.mergeTimelineCollectedStyles(innerTimeline);

    // we do this because the window between this timeline and the sub timeline
    // should ensure that the styles within are exactly the same as they were before
    context.transformIntoNewTimeline(startTime + duration);
    context.previousNode = ast;
    return null;
  }

  @override
  Object? visitQuery(QueryAst ast, covariant AnimationTimelineContext context) {
    // in the event that the first step before this is a style step we need
    // to ensure the styles are applied before the children are animated
    final startTime = context.currentTimeline.currentTime;
    final options = ast.options;
    final num delay = options != null && jsTruthy(options.delay) ? resolveTimingValue(options.delay!) : 0;

    if (delay != 0 &&
        (context.previousNode?.type == AnimationMetadataType.style ||
            (startTime == 0 && context.currentTimeline.hasCurrentStyleProperties()))) {
      context.currentTimeline.snapshotCurrentStyles();
      context.previousNode = null;
    }

    var furthestTime = startTime;
    final elms = context.invokeQuery(
      ast.selector,
      ast.originalSelector,
      ast.limit,
      ast.includeSelf,
      options?.optional ?? false,
      context.errors,
    );

    context.currentQueryTotal = elms.length;
    TimelineBuilder? sameElementTimeline;
    for (var i = 0; i < elms.length; i++) {
      final element = elms[i];
      context.currentQueryIndex = i;
      final innerContext = context.createSubContext(options, element);
      if (delay != 0) {
        innerContext.delayNextStep(delay);
      }

      if (context.driver.dom.isSameNode(element, context.element)) {
        sameElementTimeline = innerContext.currentTimeline;
      }

      visitDslNode(this, ast.animation, innerContext);

      // this is here just incase the inner steps only contain or end
      // with a style() call (which is here to signal that this is a preparatory
      // call to style an element before it is animated again)
      innerContext.currentTimeline.applyStylesToKeyframe();

      final endTime = innerContext.currentTimeline.currentTime;
      furthestTime = math.max(furthestTime, endTime);
    }

    context.currentQueryIndex = 0;
    context.currentQueryTotal = 0;
    context.transformIntoNewTimeline(furthestTime);

    if (sameElementTimeline != null) {
      context.currentTimeline.mergeTimelineCollectedStyles(sameElementTimeline);
      context.currentTimeline.snapshotCurrentStyles();
    }

    context.previousNode = ast;
    return null;
  }

  @override
  Object? visitStagger(StaggerAst ast, covariant AnimationTimelineContext context) {
    final parentContext = context.parentContext!;
    final tl = context.currentTimeline;
    final timings = ast.timings;
    final duration = timings.duration.abs();
    final maxTime = duration * (context.currentQueryTotal - 1);
    var delay = duration * context.currentQueryIndex;

    final staggerTransformer = timings.duration < 0 ? 'reverse' : timings.easing;
    switch (staggerTransformer) {
      case 'reverse':
        delay = maxTime - delay;
      case 'full':
        delay = parentContext.currentStaggerTime;
    }

    final timeline = context.currentTimeline;
    if (delay != 0) {
      timeline.delayNextStep(delay);
    }

    final startingTime = timeline.currentTime;
    visitDslNode(this, ast.animation, context);
    context.previousNode = ast;

    // time = duration + delay
    // the reason why this computation is so complex is because
    // the inner timeline may either have a delay value or a stretched
    // keyframe depending on if a subtimeline is not used or is used.
    parentContext.currentStaggerTime =
        (tl.currentTime - startingTime) + (tl.startTime - parentContext.currentTimeline.startTime);
    return null;
  }
}

typedef StyleAtTime = ({num time, Object value});

class AnimationTimelineContext {
  AnimationTimelineContext(
    this.driver,
    this.element,
    this.subInstructions,
    this._enterClassName,
    this._leaveClassName,
    this.errors,
    this.timelines, [
    TimelineBuilder? initialTimeline,
  ]) {
    currentTimeline = initialTimeline ?? TimelineBuilder(driver, element, 0);
    timelines.add(currentTimeline);
  }

  /// Angular's private `_driver` (also used here for node identity).
  final AnimationDriver driver;
  final Object element;
  final ElementInstructionMap subInstructions;
  final String _enterClassName;
  final String _leaveClassName;
  final List<RuntimeError> errors;
  final List<TimelineBuilder> timelines;

  AnimationTimelineContext? parentContext;
  late TimelineBuilder currentTimeline;
  AnimateTimings? currentAnimateTimings;

  /// The previous visited node; null stands for Angular's
  /// `DEFAULT_NOOP_PREVIOUS_NODE` (an empty object without a `type`).
  Ast? previousNode;
  int subContextCount = 0;
  MutableAnimationOptions options = MutableAnimationOptions();
  int currentQueryIndex = 0;
  int currentQueryTotal = 0;
  num currentStaggerTime = 0;

  Map<String, Object?>? get params => options.params;

  void updateOptions(AnimationOptions? options, [bool skipIfExists = false]) {
    if (options == null) return;

    final newOptions = options;
    final optionsToUpdate = this.options;

    // NOTE: this will get patched up when other animation methods support duration overrides
    final duration = optionsDuration(newOptions);
    if (duration != null) {
      optionsToUpdate.duration = resolveTimingValue(duration);
    }

    if (newOptions.delay != null) {
      optionsToUpdate.delay = resolveTimingValue(newOptions.delay!);
    }

    final newParams = newOptions.params;
    if (jsTruthy(newParams)) {
      var paramsToUpdate = optionsToUpdate.params;
      if (paramsToUpdate == null) {
        paramsToUpdate = this.options.params = <String, Object?>{};
      }

      newParams!.forEach((name, value) {
        if (!skipIfExists || !paramsToUpdate!.containsKey(name)) {
          paramsToUpdate![name] = interpolateParams(value, paramsToUpdate, errors);
        }
      });
    }
  }

  MutableAnimationOptions _copyOptions() {
    final options = MutableAnimationOptions();
    final oldParams = this.options.params;
    if (oldParams != null) {
      options.params = Map<String, Object?>.of(oldParams);
    }
    return options;
  }

  AnimationTimelineContext createSubContext([AnimationOptions? options, Object? element, num? newTime]) {
    final target = element ?? this.element;
    final context = AnimationTimelineContext(
      driver,
      target,
      subInstructions,
      _enterClassName,
      _leaveClassName,
      errors,
      timelines,
      currentTimeline.fork(target, newTime ?? 0),
    );
    context.previousNode = previousNode;
    context.currentAnimateTimings = currentAnimateTimings;

    context.options = _copyOptions();
    context.updateOptions(options);

    context.currentQueryIndex = currentQueryIndex;
    context.currentQueryTotal = currentQueryTotal;
    context.parentContext = this;
    subContextCount++;
    return context;
  }

  TimelineBuilder transformIntoNewTimeline([num? newTime]) {
    previousNode = null;
    currentTimeline = currentTimeline.fork(element, newTime);
    timelines.add(currentTimeline);
    return currentTimeline;
  }

  AnimateTimings appendInstructionToTimeline(AnimationTimelineInstruction instruction, num? duration, num? delay) {
    final updatedTimings = AnimateTimings(
      duration: duration ?? instruction.duration,
      delay: currentTimeline.currentTime + (delay ?? 0) + instruction.delay,
      easing: '',
    );
    final builder = SubTimelineBuilder(
      driver,
      instruction.element,
      instruction.keyframes,
      instruction.preStyleProps,
      instruction.postStyleProps,
      updatedTimings,
      instruction.stretchStartingKeyframe,
    );
    timelines.add(builder);
    return updatedTimings;
  }

  void incrementTime(num time) {
    currentTimeline.forwardTime(currentTimeline.duration + time);
  }

  void delayNextStep(num delay) {
    // negative delays are not yet supported
    if (delay > 0) {
      currentTimeline.delayNextStep(delay);
    }
  }

  List<Object> invokeQuery(
      String selector, String originalSelector, int limit, bool includeSelf, bool optional, List<RuntimeError> errors) {
    final results = <Object>[];
    if (includeSelf) {
      results.add(element);
    }
    if (selector.isNotEmpty) {
      // only if :self is used then the selector can be empty
      selector = selector.replaceAll(_enterToken, '.$_enterClassName');
      selector = selector.replaceAll(_leaveToken, '.$_leaveClassName');
      final multi = limit != 1;
      var elements = driver.query(element, selector, multi);
      if (limit != 0) {
        final length = elements.length;
        elements = limit < 0
            ? elements.sublist(math.max(0, length + limit), length)
            : elements.sublist(0, math.min(limit, length));
      }
      results.addAll(elements);
    }

    if (!optional && results.isEmpty) {
      errors.add(invalidQuery(originalSelector));
    }
    return results;
  }
}

class TimelineBuilder {
  TimelineBuilder(this._driver, this.element, this.startTime, [Map<Object, StyleDataMap>? elementTimelineStylesLookup])
      : _elementTimelineStylesLookup = elementTimelineStylesLookup ?? <Object, StyleDataMap>{} {
    final globalTimelineStyles = _elementTimelineStylesLookup[element];
    if (globalTimelineStyles == null) {
      _globalTimelineStyles = _localTimelineStyles;
      _elementTimelineStylesLookup[element] = _localTimelineStyles;
    } else {
      _globalTimelineStyles = globalTimelineStyles;
    }
    _loadKeyframe();
  }

  // ignore: unused_field
  final AnimationDriver _driver;
  final Object element;
  num startTime;
  final Map<Object, StyleDataMap> _elementTimelineStylesLookup;

  num duration = 0;
  String? easing;
  StyleDataMap _previousKeyframe = <String, Object>{};
  StyleDataMap _currentKeyframe = <String, Object>{};
  final Map<num, StyleDataMap> _keyframes = <num, StyleDataMap>{};
  final Map<String, StyleAtTime> _styleSummary = <String, StyleAtTime>{};
  final StyleDataMap _localTimelineStyles = <String, Object>{};
  late final StyleDataMap _globalTimelineStyles;
  final StyleDataMap _pendingStyles = <String, Object>{};
  final StyleDataMap _backFill = <String, Object>{};
  StyleDataMap? _currentEmptyStepKeyframe;

  bool containsAnimation() {
    switch (_keyframes.length) {
      case 0:
        return false;
      case 1:
        return hasCurrentStyleProperties();
      default:
        return true;
    }
  }

  bool hasCurrentStyleProperties() => _currentKeyframe.isNotEmpty;

  num get currentTime => startTime + duration;

  void delayNextStep(num delay) {
    // in the event that a style() step is placed right before a stagger()
    // and that style() step is the very first style() value in the animation
    // then we need to make a copy of the keyframe [0, copy, 1] so that the delay
    // properly applies the style() values to work with the stagger...
    final hasPreStyleStep = _keyframes.length == 1 && _pendingStyles.isNotEmpty;

    if (duration != 0 || hasPreStyleStep) {
      forwardTime(currentTime + delay);
      if (hasPreStyleStep) {
        snapshotCurrentStyles();
      }
    } else {
      startTime += delay;
    }
  }

  TimelineBuilder fork(Object element, [num? currentTime]) {
    applyStylesToKeyframe();
    return TimelineBuilder(
      _driver,
      element,
      currentTime != null && currentTime != 0 ? currentTime : this.currentTime,
      _elementTimelineStylesLookup,
    );
  }

  void _loadKeyframe() {
    _previousKeyframe = _currentKeyframe;
    var currentKeyframe = _keyframes[duration];
    if (currentKeyframe == null) {
      currentKeyframe = <String, Object>{};
      _keyframes[duration] = currentKeyframe;
    }
    _currentKeyframe = currentKeyframe;
  }

  void forwardFrame() {
    duration += _oneFrameInMilliseconds;
    _loadKeyframe();
  }

  void forwardTime(num time) {
    applyStylesToKeyframe();
    duration = time;
    _loadKeyframe();
  }

  void _updateStyle(String prop, Object value) {
    _localTimelineStyles[prop] = value;
    _globalTimelineStyles[prop] = value;
    _styleSummary[prop] = (time: currentTime, value: value);
  }

  bool allowOnlyTimelineStyles() => !identical(_currentEmptyStepKeyframe, _currentKeyframe);

  void applyEmptyStep(String? easing) {
    if (easing != null && easing.isNotEmpty) {
      _previousKeyframe['easing'] = easing;
    }

    // special case for animate(duration):
    // all missing styles are filled with a `*` value then
    // if any destination styles are filled in later on the same
    // keyframe then they will override the overridden styles
    // We use `_globalTimelineStyles` here because there may be
    // styles in previous keyframes that are not present in this timeline
    _globalTimelineStyles.forEach((prop, value) {
      _backFill[prop] = jsTruthy(value) ? value : AUTO_STYLE;
      _currentKeyframe[prop] = AUTO_STYLE;
    });
    _currentEmptyStepKeyframe = _currentKeyframe;
  }

  /// [input] holds [StyleDataMap]s and `'*'` tokens.
  void setStyles(List<Object> input, String? easing, List<RuntimeError> errors, [AnimationOptions? options]) {
    if (easing != null && easing.isNotEmpty) {
      _previousKeyframe['easing'] = easing;
    }
    final params = options?.params ?? const <String, Object?>{};
    final styles = _flattenStyles(input, _globalTimelineStyles);
    styles.forEach((prop, value) {
      final val = interpolateParams(value, params, errors)!;
      _pendingStyles[prop] = val;
      if (!_localTimelineStyles.containsKey(prop)) {
        _backFill[prop] = _globalTimelineStyles[prop] ?? AUTO_STYLE;
      }
      _updateStyle(prop, val);
    });
  }

  void applyStylesToKeyframe() {
    if (_pendingStyles.isEmpty) return;

    _pendingStyles.forEach((prop, val) {
      _currentKeyframe[prop] = val;
    });
    _pendingStyles.clear();

    _localTimelineStyles.forEach((prop, val) {
      if (!_currentKeyframe.containsKey(prop)) {
        _currentKeyframe[prop] = val;
      }
    });
  }

  void snapshotCurrentStyles() {
    _localTimelineStyles.forEach((prop, val) {
      _pendingStyles[prop] = val;
      // Angular writes `_localTimelineStyles` while iterating it (same
      // keys, so the iteration is unaffected).
      _globalTimelineStyles[prop] = val;
      _styleSummary[prop] = (time: currentTime, value: val);
    });
  }

  StyleDataMap? getFinalKeyframe() => _keyframes[duration];

  /// Note: Angular's `for (let prop in this._currentKeyframe)` over a `Map`
  /// enumerates nothing, so this is always empty there; the keys of the
  /// current keyframe are returned here (unused by the engine).
  List<String> get properties => _currentKeyframe.keys.toList();

  void mergeTimelineCollectedStyles(TimelineBuilder timeline) {
    timeline._styleSummary.forEach((prop, details1) {
      final details0 = _styleSummary[prop];
      if (details0 == null || details1.time > details0.time) {
        _updateStyle(prop, details1.value);
      }
    });
  }

  AnimationTimelineInstruction buildKeyframes() {
    applyStylesToKeyframe();
    final preStyleProps = <String>{};
    final postStyleProps = <String>{};
    final isEmpty = _keyframes.length == 1 && duration == 0;

    var finalKeyframes = <StyleDataMap>[];
    _keyframes.forEach((time, keyframe) {
      final finalKeyframe = <String, Object>{..._backFill, ...keyframe};
      finalKeyframe.forEach((prop, value) {
        if (value == PRE_STYLE) {
          preStyleProps.add(prop);
        } else if (value == AUTO_STYLE) {
          postStyleProps.add(prop);
        }
      });
      if (!isEmpty) {
        finalKeyframe['offset'] = time / duration;
      }
      finalKeyframes.add(finalKeyframe);
    });

    final preProps = preStyleProps.toList();
    final postProps = postStyleProps.toList();

    // special case for a 0-second animation (which is designed just to place styles onscreen)
    if (isEmpty) {
      final kf0 = finalKeyframes[0];
      final kf1 = Map<String, Object>.of(kf0);
      kf0['offset'] = 0;
      kf1['offset'] = 1;
      finalKeyframes = [kf0, kf1];
    }

    return createTimelineInstruction(
      element,
      finalKeyframes,
      preProps,
      postProps,
      duration,
      startTime,
      easing,
      false,
    );
  }
}

class SubTimelineBuilder extends TimelineBuilder {
  SubTimelineBuilder(
    AnimationDriver driver,
    Object element,
    this.keyframes,
    this.preStyleProps,
    this.postStyleProps,
    AnimateTimings timings, [
    this._stretchStartingKeyframe = false,
  ])  : timings = AnimateTimings(duration: timings.duration, delay: timings.delay, easing: timings.easing),
        super(driver, element, timings.delay);

  AnimateTimings timings;
  List<StyleDataMap> keyframes;
  List<String> preStyleProps;
  List<String> postStyleProps;
  final bool _stretchStartingKeyframe;

  @override
  bool containsAnimation() => keyframes.length > 1;

  @override
  AnimationTimelineInstruction buildKeyframes() {
    var keyframes = this.keyframes;
    var delay = timings.delay;
    var duration = timings.duration;
    var easing = timings.easing;
    if (_stretchStartingKeyframe && delay != 0) {
      final newKeyframes = <StyleDataMap>[];
      final totalTime = duration + delay;
      final startingGap = delay / totalTime;

      // the original starting keyframe now starts once the delay is done
      final newFirstKeyframe = Map<String, Object>.of(keyframes[0]);
      newFirstKeyframe['offset'] = 0;
      newKeyframes.add(newFirstKeyframe);

      final oldFirstKeyframe = Map<String, Object>.of(keyframes[0]);
      oldFirstKeyframe['offset'] = _roundOffset(startingGap);
      newKeyframes.add(oldFirstKeyframe);

      /*
        When the keyframe is stretched then it means that the delay before the animation
        starts is gone. Instead the first keyframe is placed at the start of the animation
        and it is then copied to where it starts when the original delay is over. This basically
        means nothing animates during that delay, but the styles are still rendered. For this
        to work the original offset values that exist in the original keyframes must be "warped"
        so that they can take the new keyframe + delay into account.

        delay=1000, duration=1000, keyframes = 0 .5 1

        turns into

        delay=0, duration=2000, keyframes = 0 .33 .66 1
       */

      // offsets between 1 ... n -1 are all warped by the keyframe stretch
      final limit = keyframes.length - 1;
      for (var i = 1; i <= limit; i++) {
        final kf = Map<String, Object>.of(keyframes[i]);
        final oldOffset = kf['offset'] as num;
        final timeAtKeyframe = delay + oldOffset * duration;
        kf['offset'] = _roundOffset(timeAtKeyframe / totalTime);
        newKeyframes.add(kf);
      }

      // the new starting keyframe should be added at the start
      duration = totalTime;
      delay = 0;
      easing = '';

      keyframes = newKeyframes;
    }

    return createTimelineInstruction(
      element,
      keyframes,
      preStyleProps,
      postStyleProps,
      duration,
      delay,
      easing,
      true,
    );
  }
}

num _roundOffset(num offset, [int decimalPoints = 3]) {
  final mult = math.pow(10, decimalPoints - 1);
  return jsRound(offset * mult) / mult;
}

StyleDataMap _flattenStyles(List<Object> input, StyleDataMap allStyles) {
  final styles = <String, Object>{};
  // Angular iterates one `allStyles.keys()` iterator, shared by every `'*'`
  // token: only the first token sees the properties.
  var allPropertiesConsumed = false;
  for (final token in input) {
    if (token == '*') {
      if (!allPropertiesConsumed) {
        allPropertiesConsumed = true;
        for (final prop in allStyles.keys) {
          styles[prop] = AUTO_STYLE;
        }
      }
    } else {
      styles.addAll(token as StyleDataMap);
    }
  }
  return styles;
}
