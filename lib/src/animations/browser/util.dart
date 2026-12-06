// Port of angular/packages/animations/browser/src/util.ts.
//
// Helpers touching `element.style` / `getComputedStyle` take the
// [AnimationDom] of the driver (ngx nodes are opaque platform objects).
import '../../common/util/js.dart' show jsParseFloat, jsToString;
import '../animation_metadata.dart';
import '../errors.dart';
import 'dsl/animation_ast.dart';
import 'dsl/animation_dsl_visitor.dart';
import 'error_helpers.dart';
import 'render/animation_dom.dart';

const int _oneSecond = 1000;

const String SUBSTITUTION_EXPR_START = '{{';
const String SUBSTITUTION_EXPR_END = '}}';
const String ENTER_CLASSNAME = 'ng-enter';
const String LEAVE_CLASSNAME = 'ng-leave';
const String NG_TRIGGER_CLASSNAME = 'ng-trigger';
const String NG_TRIGGER_SELECTOR = '.ng-trigger';
const String NG_ANIMATING_CLASSNAME = 'ng-animating';
const String NG_ANIMATING_SELECTOR = '.ng-animating';

/// A mutable, normalized copy of animation options.
///
/// Angular copies option object literals (`{...options}`) and then mutates
/// the copies (timeline contexts resolve `delay`/`duration` and merge
/// `params` into them, the transition engine fills in `params`). ngx's
/// [AnimationOptions] are immutable const objects, so those copies are
/// instances of this class, which carries every option key (`delay`,
/// `params`, `duration` of [AnimateChildOptions], `optional`/`limit` of
/// [AnimationQueryOptions]).
class MutableAnimationOptions implements AnimateChildOptions, AnimationQueryOptions {
  MutableAnimationOptions({this.delay, this.params, this.duration, this.optional, this.limit});

  /// A shallow copy of [options] (Angular's `{...options}`); [params] is
  /// shared with [options], as in Angular.
  factory MutableAnimationOptions.from(AnimationOptions options) => MutableAnimationOptions(
        delay: options.delay,
        params: options.params,
        duration: options is AnimateChildOptions ? options.duration : null,
        optional: options is AnimationQueryOptions ? options.optional : null,
        limit: options is AnimationQueryOptions ? options.limit : null,
      );

  @override
  Object? delay;

  @override
  Map<String, Object?>? params;

  @override
  Object? duration;

  @override
  bool? optional;

  @override
  int? limit;
}

/// `options.duration` of any options object (Angular reads it through `any`).
Object? optionsDuration(AnimationOptions options) => options is AnimateChildOptions ? options.duration : null;

final RegExp _timingValueRegex = RegExp(r'^(-?[\.\d]+)(m?s)');

num resolveTimingValue(Object value) {
  if (value is num) return value;

  final matches = _timingValueRegex.firstMatch(value as String);
  if (matches == null) return 0;

  return _convertTimeValueToMS(jsParseFloat(matches[1]!), matches[2]!);
}

num _convertTimeValueToMS(num value, String unit) {
  switch (unit) {
    case 's':
      return value * _oneSecond;
    default: // ms or something else
      return value;
  }
}

/// [timings] is a timing string, a `num` or an [AnimateTimings].
AnimateTimings resolveTiming(Object timings, List<RuntimeError> errors, [bool allowNegativeValues = false]) {
  return timings is AnimateTimings ? timings : _parseTimeExpression(timings, errors, allowNegativeValues);
}

final RegExp _parseTimeExpressionRegex =
    RegExp(r'^(-?[\.\d]+)(m?s)(?:\s+(-?[\.\d]+)(m?s))?(?:\s+([-a-z]+(?:\(.+?\))?))?$', caseSensitive: false);

AnimateTimings _parseTimeExpression(Object exp, List<RuntimeError> errors, bool allowNegativeValues) {
  num duration;
  num delay = 0;
  var easing = '';
  if (exp is String) {
    final matches = _parseTimeExpressionRegex.firstMatch(exp);
    if (matches == null) {
      errors.add(invalidTimingValue(exp));
      return const AnimateTimings(duration: 0, delay: 0, easing: '');
    }

    duration = _convertTimeValueToMS(jsParseFloat(matches[1]!), matches[2]!);

    final delayMatch = matches[3];
    if (delayMatch != null) {
      delay = _convertTimeValueToMS(jsParseFloat(delayMatch), matches[4]!);
    }

    final easingVal = matches[5];
    if (easingVal != null && easingVal.isNotEmpty) {
      easing = easingVal;
    }
  } else {
    duration = exp as num;
  }

  if (!allowNegativeValues) {
    var containsErrors = false;
    final startIndex = errors.length;
    if (duration < 0) {
      errors.add(negativeStepValue());
      containsErrors = true;
    }
    if (delay < 0) {
      errors.add(negativeDelayValue());
      containsErrors = true;
    }
    if (containsErrors) {
      errors.insert(startIndex, invalidTimingValue(jsToString(exp)));
    }
  }

  return AnimateTimings(duration: duration, delay: delay, easing: easing);
}

/// Angular converts `ɵStyleData` object keyframes into `ɵStyleDataMap`s; in
/// Dart both are maps, so the keyframes are returned as they are (Angular
/// also returns the same array when it already holds maps).
List<StyleDataMap> normalizeKeyframes(List<StyleDataMap> keyframes) => keyframes;

/// [styles] is a [StyleDataMap] or a `List<StyleDataMap>`.
///
/// Note: Angular's `new Map(...styles)` only copies the *first* map of a
/// list (the `Map` constructor ignores extra arguments); this port keeps
/// that behavior.
StyleDataMap normalizeStyles(Object styles) {
  if (styles is List) {
    return styles.isEmpty ? <String, Object>{} : Map<String, Object>.of(styles[0] as StyleDataMap);
  }
  return Map<String, Object>.of(styles as StyleDataMap);
}

/// Writes [styles] on `element.style` (camelCase properties); when
/// [formerStyles] is given, the previous inline value of every property it
/// lacks is recorded in it first.
void setStyles(AnimationDom dom, Object element, StyleDataMap styles, [StyleDataMap? formerStyles]) {
  styles.forEach((prop, val) {
    final camelProp = dashCaseToCamelCase(prop);
    if (formerStyles != null && !formerStyles.containsKey(prop)) {
      formerStyles[prop] = dom.getStyle(element, camelProp);
    }
    dom.setStyle(element, camelProp, val is String ? val : jsToString(val));
  });
}

void eraseStyles(AnimationDom dom, Object element, StyleDataMap styles) {
  for (final prop in styles.keys) {
    final camelProp = dashCaseToCamelCase(prop);
    dom.setStyle(element, camelProp, '');
  }
}

/// [steps] is an [AnimationMetadata] or a `List<AnimationMetadata>`.
AnimationMetadata normalizeAnimationEntry(Object steps) {
  if (steps is List) {
    if (steps.length == 1) return steps[0] as AnimationMetadata;
    return sequence(steps is List<AnimationMetadata> ? steps : List<AnimationMetadata>.from(steps));
  }
  return steps as AnimationMetadata;
}

void validateStyleParams(Object? value, AnimationOptions options, List<RuntimeError> errors) {
  final params = options.params ?? const <String, Object?>{};
  final matches = extractStyleParams(value);
  if (matches.isNotEmpty) {
    for (final varName in matches) {
      if (!params.containsKey(varName)) {
        errors.add(invalidStyleParams(varName));
      }
    }
  }
}

final RegExp _paramRegex = RegExp('$SUBSTITUTION_EXPR_START\\s*(.+?)\\s*$SUBSTITUTION_EXPR_END');

List<String> extractStyleParams(Object? value) {
  final params = <String>[];
  if (value is String) {
    for (final match in _paramRegex.allMatches(value)) {
      params.add(match[1]!);
    }
  }
  return params;
}

/// Replaces the `{{ name }}` substitutions of [value] (a `String` or `num`)
/// with [params]; numeric values are returned as they are when nothing was
/// substituted.
Object? interpolateParams(Object? value, Map<String, Object?> params, List<RuntimeError> errors) {
  final original = value is String ? value : jsToString(value);
  if (!original.contains(SUBSTITUTION_EXPR_START)) return value;
  final str = original.replaceAllMapped(_paramRegex, (m) {
    final varName = m[1]!;
    var localVal = params[varName];
    // this means that the value was never overridden by the data passed in by the user
    if (localVal == null) {
      errors.add(invalidParamValue(varName));
      localVal = '';
    }
    return localVal is String ? localVal : jsToString(localVal);
  });

  // we do this to assert that numeric values stay as they are
  return str == original ? value : str;
}

final RegExp _dashCaseRegexp = RegExp('-+([a-z0-9])');

String dashCaseToCamelCase(String input) {
  if (!input.contains('-')) return input;
  return input.replaceAllMapped(_dashCaseRegexp, (m) => m[1]!.toUpperCase());
}

final RegExp _camelCaseRegexp = RegExp('([a-z])([A-Z])');

String camelCaseToDashCase(String input) =>
    input.replaceAllMapped(_camelCaseRegexp, (m) => '${m[1]}-${m[2]}').toLowerCase();

bool allowPreviousPlayerStylesMerge(num duration, num delay) => duration == 0 || delay == 0;

List<StyleDataMap> balancePreviousStylesIntoKeyframes(
    AnimationDom dom, Object element, List<StyleDataMap> keyframes, StyleDataMap previousStyles) {
  if (previousStyles.isNotEmpty && keyframes.isNotEmpty) {
    final startingKeyframe = keyframes[0];
    final missingStyleProps = <String>[];
    previousStyles.forEach((prop, val) {
      if (!startingKeyframe.containsKey(prop)) {
        missingStyleProps.add(prop);
      }
      startingKeyframe[prop] = val;
    });

    if (missingStyleProps.isNotEmpty) {
      for (var i = 1; i < keyframes.length; i++) {
        final kf = keyframes[i];
        for (final prop in missingStyleProps) {
          kf[prop] = computeStyle(dom, element, prop);
        }
      }
    }
  }
  return keyframes;
}

/// Dispatches [node] to [visitor]: an [AnimationDslVisitor] for
/// [AnimationMetadata] nodes, an [AstVisitor] for [Ast] nodes (Angular's two
/// `visitDslNode` overloads).
Object? visitDslNode(Object visitor, Object node, Object? context) {
  if (node is Ast) {
    final v = visitor as AstVisitor;
    switch (node.type) {
      case AnimationMetadataType.trigger:
        return v.visitTrigger(node as TriggerAst, context);
      case AnimationMetadataType.state:
        return v.visitState(node as StateAst, context);
      case AnimationMetadataType.transition:
        return v.visitTransition(node as TransitionAst, context);
      case AnimationMetadataType.sequence:
        return v.visitSequence(node as SequenceAst, context);
      case AnimationMetadataType.group:
        return v.visitGroup(node as GroupAst, context);
      case AnimationMetadataType.animate:
        return v.visitAnimate(node as AnimateAst, context);
      case AnimationMetadataType.keyframes:
        return v.visitKeyframes(node as KeyframesAst, context);
      case AnimationMetadataType.style:
        return v.visitStyle(node as StyleAst, context);
      case AnimationMetadataType.reference:
        return v.visitReference(node as ReferenceAst, context);
      case AnimationMetadataType.animateChild:
        return v.visitAnimateChild(node as AnimateChildAst, context);
      case AnimationMetadataType.animateRef:
        return v.visitAnimateRef(node as AnimateRefAst, context);
      case AnimationMetadataType.query:
        return v.visitQuery(node as QueryAst, context);
      case AnimationMetadataType.stagger:
        return v.visitStagger(node as StaggerAst, context);
    }
  }
  if (node is AnimationMetadata) {
    final v = visitor as AnimationDslVisitor;
    switch (node.type) {
      case AnimationMetadataType.trigger:
        return v.visitTrigger(node as AnimationTriggerMetadata, context);
      case AnimationMetadataType.state:
        return v.visitState(node as AnimationStateMetadata, context);
      case AnimationMetadataType.transition:
        return v.visitTransition(node as AnimationTransitionMetadata, context);
      case AnimationMetadataType.sequence:
        return v.visitSequence(node as AnimationSequenceMetadata, context);
      case AnimationMetadataType.group:
        return v.visitGroup(node as AnimationGroupMetadata, context);
      case AnimationMetadataType.animate:
        return v.visitAnimate(node as AnimationAnimateMetadata, context);
      case AnimationMetadataType.keyframes:
        return v.visitKeyframes(node as AnimationKeyframesSequenceMetadata, context);
      case AnimationMetadataType.style:
        return v.visitStyle(node as AnimationStyleMetadata, context);
      case AnimationMetadataType.reference:
        return v.visitReference(node as AnimationReferenceMetadata, context);
      case AnimationMetadataType.animateChild:
        return v.visitAnimateChild(node as AnimationAnimateChildMetadata, context);
      case AnimationMetadataType.animateRef:
        return v.visitAnimateRef(node as AnimationAnimateRefMetadata, context);
      case AnimationMetadataType.query:
        return v.visitQuery(node as AnimationQueryMetadata, context);
      case AnimationMetadataType.stagger:
        return v.visitStagger(node as AnimationStaggerMetadata, context);
    }
  }
  throw invalidNodeType('$node');
}

/// `window.getComputedStyle(element)[prop]`.
String computeStyle(AnimationDom dom, Object element, String prop) => dom.computeStyle(element, prop);
