// Port of angular/packages/animations/browser/src/dsl/animation_transition_factory.ts.
import 'dart:math' as math;

import '../../../common/util/console.dart' show consoleWarn;
import '../../../common/util/js.dart' show jsToString, jsTruthy;
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../render/animation_driver.dart';
import '../render/shared.dart' show getOrSetDefaultValue;
import '../util.dart';
import 'animation_ast.dart';
import 'animation_timeline_builder.dart';
import 'animation_timeline_instruction.dart';
import 'animation_transition_instruction.dart';
import 'element_instruction_map.dart';
import 'style_normalization/animation_style_normalizer.dart';

const Map<String, Object?> _emptyObject = {};

/// A transition of a trigger: matches state changes and builds their
/// [AnimationTransitionInstruction]s.
class AnimationTransitionFactory {
  AnimationTransitionFactory(this._triggerName, this.ast, this._stateStyles);

  final String _triggerName;
  final TransitionAst ast;
  final Map<String, AnimationStateStyles> _stateStyles;

  bool match(Object? currentState, Object? nextState, Object? element, Map<String, Object?> params) {
    return _oneOrMoreTransitionsMatch(ast.matchers, currentState, nextState, element, params);
  }

  /// [stateName] is any state value; null selects the `'*'` state styles.
  StyleDataMap buildStyles(Object? stateName, Map<String, Object?> params, List<RuntimeError> errors) {
    var styler = _stateStyles['*'];
    if (stateName != null) {
      styler = _stateStyles[stateName is String ? stateName : jsToString(stateName)] ?? styler;
    }
    return styler != null ? styler.buildStyles(params, errors) : <String, Object>{};
  }

  AnimationTransitionInstruction build(
    AnimationDriver driver,
    Object element,
    Object? currentState,
    Object? nextState,
    String enterClassName,
    String leaveClassName, [
    AnimationOptions? currentOptions,
    AnimationOptions? nextOptions,
    ElementInstructionMap? subInstructions,
    bool skipAstBuild = false,
  ]) {
    final errors = <RuntimeError>[];

    final transitionAnimationParams = _paramsOrEmpty(ast.options?.params);
    final currentAnimationParams = _paramsOrEmpty(currentOptions?.params);
    final currentStateStyles = buildStyles(currentState, currentAnimationParams, errors);
    final nextAnimationParams = _paramsOrEmpty(nextOptions?.params);
    final nextStateStyles = buildStyles(nextState, nextAnimationParams, errors);

    final queriedElements = <Object>{};
    final preStyleMap = <Object, Set<String>>{};
    final postStyleMap = <Object, Set<String>>{};
    final isRemoval = nextState == 'void';

    final animationOptions = MutableAnimationOptions(
      params: _applyParamDefaults(nextAnimationParams, transitionAnimationParams),
      delay: ast.options?.delay,
    );

    final timelines = skipAstBuild
        ? <AnimationTimelineInstruction>[]
        : buildAnimationTimelines(
            driver,
            element,
            ast.animation,
            enterClassName,
            leaveClassName,
            currentStateStyles,
            nextStateStyles,
            animationOptions,
            subInstructions,
            errors,
          );

    num totalTime = 0;
    for (final tl in timelines) {
      totalTime = math.max(tl.duration + tl.delay, totalTime);
    }

    if (errors.isNotEmpty) {
      return createTransitionInstruction(
        element,
        _triggerName,
        currentState,
        nextState,
        isRemoval,
        currentStateStyles,
        nextStateStyles,
        [],
        [],
        preStyleMap,
        postStyleMap,
        totalTime,
        errors,
      );
    }

    for (final tl in timelines) {
      final elm = tl.element;
      final preProps = getOrSetDefaultValue(preStyleMap, elm, <String>{});
      preProps.addAll(tl.preStyleProps);

      final postProps = getOrSetDefaultValue(postStyleMap, elm, <String>{});
      postProps.addAll(tl.postStyleProps);

      if (!driver.dom.isSameNode(elm, element)) {
        queriedElements.add(elm);
      }
    }

    if (ngDevModeEnabled) {
      _checkNonAnimatableInTimelines(timelines, _triggerName, driver);
    }

    return createTransitionInstruction(
      element,
      _triggerName,
      currentState,
      nextState,
      isRemoval,
      currentStateStyles,
      nextStateStyles,
      timelines,
      queriedElements.toList(),
      preStyleMap,
      postStyleMap,
      totalTime,
    );
  }
}

/// `(params) || EMPTY_OBJECT`.
Map<String, Object?> _paramsOrEmpty(Map<String, Object?>? params) => jsTruthy(params) ? params! : _emptyObject;

/// Checks inside a set of timelines if they try to animate a css property
/// which is not considered animatable, in that case it prints a warning on
/// the console. Besides that the function doesn't have any other effect.
///
/// Note: this check is done here after the timelines are built instead of
/// doing on a lower level so that we can make sure that the warning appears
/// only once per instruction (we can aggregate here all the issues instead of
/// finding them separately).
void _checkNonAnimatableInTimelines(
    List<AnimationTimelineInstruction> timelines, String triggerName, AnimationDriver driver) {
  const allowedNonAnimatableProps = <String>{
    // 'easing' is a utility/synthetic prop we use to represent
    // easing functions, it represents a property of the animation
    // which is not animatable but different values can be used
    // in different steps
    'easing',
  };

  final invalidNonAnimatableProps = <String>{};

  for (final timeline in timelines) {
    final nonAnimatablePropsInitialValues = <String, Object>{};
    for (final keyframe in timeline.keyframes) {
      keyframe.forEach((prop, value) {
        if (allowedNonAnimatableProps.contains(prop)) return;
        if (!driver.validateAnimatableStyleProperty(prop)) {
          if (nonAnimatablePropsInitialValues.containsKey(prop) && !invalidNonAnimatableProps.contains(prop)) {
            final propInitialValue = nonAnimatablePropsInitialValues[prop];
            if (propInitialValue != value) {
              invalidNonAnimatableProps.add(prop);
            }
          } else {
            nonAnimatablePropsInitialValues[prop] = value;
          }
        }
      });
    }
  }

  if (invalidNonAnimatableProps.isNotEmpty) {
    consoleWarn('Warning: The animation trigger "$triggerName" is attempting to animate the following'
        ' not animatable properties: '
        '${invalidNonAnimatableProps.join(', ')}\n'
        '(to check the list of all animatable properties visit '
        'https://developer.mozilla.org/en-US/docs/Web/CSS/CSS_animated_properties)');
  }
}

bool _oneOrMoreTransitionsMatch(List<TransitionMatcherFn> matchFns, Object? currentState, Object? nextState,
    Object? element, Map<String, Object?> params) {
  for (final fn in matchFns) {
    if (fn(currentState, nextState, element, params)) return true;
  }
  return false;
}

Map<String, Object?> _applyParamDefaults(Map<String, Object?> userParams, Map<String, Object?> defaults) {
  final result = Map<String, Object?>.of(defaults);
  userParams.forEach((key, value) {
    if (value != null) {
      result[key] = value;
    }
  });
  return result;
}

/// The styles of a `state()` of a trigger, with its default params.
class AnimationStateStyles {
  AnimationStateStyles(this._styles, this._defaultParams, this._normalizer);

  final StyleAst _styles;
  final Map<String, Object?> _defaultParams;
  final AnimationStyleNormalizer _normalizer;

  StyleDataMap buildStyles(Map<String, Object?> params, List<RuntimeError> errors) {
    final finalStyles = <String, Object>{};
    final combinedParams = _applyParamDefaults(params, _defaultParams);
    for (final value in _styles.styles) {
      if (value is! String) {
        (value as StyleDataMap).forEach((prop, val) {
          if (jsTruthy(val)) {
            val = interpolateParams(val, combinedParams, errors)!;
          }
          final normalizedProp = _normalizer.normalizePropertyName(prop, errors);
          val = _normalizer.normalizeStyleValue(prop, normalizedProp, val, errors);
          finalStyles[prop] = val;
        });
      }
    }
    return finalStyles;
  }
}
