// Port of angular/packages/animations/browser/src/dsl/animation_trigger.ts.
import '../../animation_metadata.dart';
import '../../errors.dart';
import 'animation_ast.dart';
import 'animation_transition_factory.dart';
import 'style_normalization/animation_style_normalizer.dart';

AnimationTrigger buildTrigger(String name, TriggerAst ast, AnimationStyleNormalizer normalizer) {
  return AnimationTrigger(name, ast, normalizer);
}

/// A built `trigger()`: its state styles and transition factories.
class AnimationTrigger {
  AnimationTrigger(this.name, this.ast, this._normalizer) {
    for (final stateAst in ast.states) {
      final defaultParams = stateAst.options?.params ?? const <String, Object?>{};
      states[stateAst.name] = AnimationStateStyles(stateAst.style, defaultParams, _normalizer);
    }

    _balanceProperties(states, 'true', '1');
    _balanceProperties(states, 'false', '0');

    for (final transitionAst in ast.transitions) {
      transitionFactories.add(AnimationTransitionFactory(name, transitionAst, states));
    }
    fallbackTransition = _createFallbackTransition(name, states, _normalizer);
  }

  final String name;
  final TriggerAst ast;
  final AnimationStyleNormalizer _normalizer;
  final List<AnimationTransitionFactory> transitionFactories = [];
  late final AnimationTransitionFactory fallbackTransition;
  final Map<String, AnimationStateStyles> states = {};

  bool get containsQueries => ast.queryCount > 0;

  AnimationTransitionFactory? matchTransition(
      Object? currentState, Object? nextState, Object? element, Map<String, Object?> params) {
    for (final f in transitionFactories) {
      if (f.match(currentState, nextState, element, params)) return f;
    }
    return null;
  }

  StyleDataMap matchStyles(Object? currentState, Map<String, Object?> params, List<RuntimeError> errors) {
    return fallbackTransition.buildStyles(currentState, params, errors);
  }
}

bool _matchAll(Object? fromState, Object? toState, Object? element, Map<String, Object?> params) => true;

AnimationTransitionFactory _createFallbackTransition(
    String triggerName, Map<String, AnimationStateStyles> states, AnimationStyleNormalizer normalizer) {
  final matchers = [_matchAll];
  final animation = SequenceAst(steps: []);
  final transition = TransitionAst(
    animation: animation,
    matchers: matchers,
    queryCount: 0,
    depCount: 0,
  );
  return AnimationTransitionFactory(triggerName, transition, states);
}

void _balanceProperties(Map<String, AnimationStateStyles> stateMap, String key1, String key2) {
  if (stateMap.containsKey(key1)) {
    if (!stateMap.containsKey(key2)) {
      stateMap[key2] = stateMap[key1]!;
    }
  } else if (stateMap.containsKey(key2)) {
    stateMap[key1] = stateMap[key2]!;
  }
}
