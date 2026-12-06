// Port of angular/packages/animations/browser/src/dsl/animation_transition_expr.ts.
import '../../../common/util/js.dart' show jsParseFloat, jsStringToNumber, jsToString;
import '../../animation_metadata.dart' show TransitionMatcherFn;
import '../../errors.dart';
import '../error_helpers.dart';

export '../../animation_metadata.dart' show TransitionMatcherFn;

const String ANY_STATE = '*';

/// [transitionValue] is a `String` expression or a [TransitionMatcherFn].
///
/// ngx addition: a two-argument `bool Function(Object? fromState, Object?
/// toState)` is accepted too (JavaScript lets Angular users pass shorter
/// functions).
List<TransitionMatcherFn> parseTransitionExpr(Object transitionValue, List<RuntimeError> errors) {
  final expressions = <TransitionMatcherFn>[];
  if (transitionValue is String) {
    for (final str in transitionValue.split(_commaSeparator)) {
      _parseInnerTransitionStr(str, expressions, errors);
    }
  } else if (transitionValue is TransitionMatcherFn) {
    expressions.add(transitionValue);
  } else {
    final fn = transitionValue as bool Function(Object?, Object?);
    expressions.add((fromState, toState, element, params) => fn(fromState, toState));
  }
  return expressions;
}

final RegExp _commaSeparator = RegExp(r'\s*,\s*');
final RegExp _transitionRegex = RegExp(r'^(\*|[-\w]+)\s*(<?[=-]>)\s*(\*|[-\w]+)$');

void _parseInnerTransitionStr(String eventStr, List<TransitionMatcherFn> expressions, List<RuntimeError> errors) {
  if (eventStr.isNotEmpty && eventStr[0] == ':') {
    final result = _parseAnimationAlias(eventStr, errors);
    if (result is TransitionMatcherFn) {
      expressions.add(result);
      return;
    }
    eventStr = result as String;
  }

  final match = _transitionRegex.firstMatch(eventStr);
  if (match == null) {
    errors.add(invalidExpression(eventStr));
    return;
  }

  final fromState = match[1]!;
  final separator = match[2]!;
  final toState = match[3]!;
  expressions.add(_makeLambdaFromStates(fromState, toState));

  final isFullAnyStateExpr = fromState == ANY_STATE && toState == ANY_STATE;
  if (separator[0] == '<' && !isFullAnyStateExpr) {
    expressions.add(_makeLambdaFromStates(toState, fromState));
  }
}

/// Returns a `String` expression or a [TransitionMatcherFn].
Object _parseAnimationAlias(String alias, List<RuntimeError> errors) {
  switch (alias) {
    case ':enter':
      return 'void => *';
    case ':leave':
      return '* => void';
    case ':increment':
      return _increment;
    case ':decrement':
      return _decrement;
    default:
      errors.add(invalidTransitionAlias(alias));
      return '* => *';
  }
}

/// `parseFloat(state)` of any state value.
double _parseFloatState(Object? state) => jsParseFloat(state is String ? state : jsToString(state));

bool _increment(Object? fromState, Object? toState, Object? element, Map<String, Object?> params) =>
    _parseFloatState(toState) > _parseFloatState(fromState);

bool _decrement(Object? fromState, Object? toState, Object? element, Map<String, Object?> params) =>
    _parseFloatState(toState) < _parseFloatState(fromState);

// DO NOT REFACTOR ... keep the follow set instantiations
// with the values intact (closure compiler for some reason
// removes follow-up lines that add the values outside of
// the constructor...
const Set<String> _trueBooleanValues = {'true', '1'};
const Set<String> _falseBooleanValues = {'false', '0'};

/// JavaScript's loose `stateName == value` between a state name of a
/// transition expression and a state value (strings compare as strings,
/// numbers and booleans numerically, other objects by their string form).
bool _looseEquals(String stateName, Object? value) {
  if (value is String) return stateName == value;
  if (value == null) return false;
  if (value is num) return jsStringToNumber(stateName) == value;
  if (value is bool) return jsStringToNumber(stateName) == (value ? 1 : 0);
  return stateName == jsToString(value);
}

TransitionMatcherFn _makeLambdaFromStates(String lhs, String rhs) {
  final lhsMatchBoolean = _trueBooleanValues.contains(lhs) || _falseBooleanValues.contains(lhs);
  final rhsMatchBoolean = _trueBooleanValues.contains(rhs) || _falseBooleanValues.contains(rhs);

  return (Object? fromState, Object? toState, Object? element, Map<String, Object?> params) {
    var lhsMatch = lhs == ANY_STATE || _looseEquals(lhs, fromState);
    var rhsMatch = rhs == ANY_STATE || _looseEquals(rhs, toState);

    if (!lhsMatch && lhsMatchBoolean && fromState is bool) {
      lhsMatch = fromState ? _trueBooleanValues.contains(lhs) : _falseBooleanValues.contains(lhs);
    }
    if (!rhsMatch && rhsMatchBoolean && toState is bool) {
      rhsMatch = toState ? _trueBooleanValues.contains(rhs) : _falseBooleanValues.contains(rhs);
    }

    return lhsMatch && rhsMatch;
  };
}
