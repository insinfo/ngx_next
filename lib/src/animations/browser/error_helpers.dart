// Port of angular/packages/animations/browser/src/error_helpers.ts.
//
// Angular's `err.message` of a RuntimeError is the formatted message
// (`NG03000: ...`); here that is `RuntimeError.toString()`.
import '../../common/util/js.dart' show jsNumberToString;
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../errors.dart';

const String _lineStart = '\n - ';

String _messages(List<RuntimeError> errors, String separator) => errors.map(errorMessage).join(separator);

/// Angular's `err.message` for an animation error.
String errorMessage(Object err) => err.toString();

RuntimeError invalidTimingValue(String exp) => RuntimeError(AnimationsRuntimeErrorCode.invalidTimingValue,
    ngDevModeEnabled ? 'The provided timing value "$exp" is invalid.' : null);

RuntimeError negativeStepValue() => RuntimeError(AnimationsRuntimeErrorCode.negativeStepValue,
    ngDevModeEnabled ? 'Duration values below 0 are not allowed for this animation step.' : null);

RuntimeError negativeDelayValue() => RuntimeError(AnimationsRuntimeErrorCode.negativeDelayValue,
    ngDevModeEnabled ? 'Delay values below 0 are not allowed for this animation step.' : null);

RuntimeError invalidStyleParams(String varName) => RuntimeError(AnimationsRuntimeErrorCode.invalidStyleParams,
    ngDevModeEnabled ? 'Unable to resolve the local animation param $varName in the given list of values' : null);

RuntimeError invalidParamValue(String varName) => RuntimeError(AnimationsRuntimeErrorCode.invalidParamValue,
    ngDevModeEnabled ? 'Please provide a value for the animation param $varName' : null);

RuntimeError invalidNodeType(String nodeType) => RuntimeError(AnimationsRuntimeErrorCode.invalidNodeType,
    ngDevModeEnabled ? 'Unable to resolve animation metadata node #$nodeType' : null);

RuntimeError invalidCssUnitValue(String userProvidedProperty, String value) => RuntimeError(
    AnimationsRuntimeErrorCode.invalidCssUnitValue,
    ngDevModeEnabled ? 'Please provide a CSS unit value for $userProvidedProperty:$value' : null);

RuntimeError invalidTrigger() => RuntimeError(AnimationsRuntimeErrorCode.invalidTrigger,
    ngDevModeEnabled ? "animation triggers cannot be prefixed with an `@` sign (e.g. trigger('@foo', [...]))" : null);

RuntimeError invalidDefinition() => RuntimeError(AnimationsRuntimeErrorCode.invalidDefinition,
    ngDevModeEnabled ? 'only state() and transition() definitions can sit inside of a trigger()' : null);

RuntimeError invalidState(String metadataName, List<String> missingSubs) => RuntimeError(
    AnimationsRuntimeErrorCode.invalidState,
    ngDevModeEnabled
        ? 'state("$metadataName", ...) must define default values for all the following style substitutions: '
            '${missingSubs.join(', ')}'
        : null);

RuntimeError invalidStyleValue(String value) => RuntimeError(AnimationsRuntimeErrorCode.invalidStyleValue,
    ngDevModeEnabled ? 'The provided style string value $value is not allowed.' : null);

RuntimeError invalidProperty(String prop) => RuntimeError(AnimationsRuntimeErrorCode.invalidProperty,
    ngDevModeEnabled ? 'The provided animation property "$prop" is not a supported CSS property for animations' : null);

RuntimeError invalidParallelAnimation(String prop, num firstStart, num firstEnd, num secondStart, num secondEnd) =>
    RuntimeError(
        AnimationsRuntimeErrorCode.invalidParallelAnimation,
        ngDevModeEnabled
            ? 'The CSS property "$prop" that exists between the times of "${jsNumberToString(firstStart)}ms" and "${jsNumberToString(firstEnd)}ms" '
                'is also being animated in a parallel animation between the times of "${jsNumberToString(secondStart)}ms" and '
                '"${jsNumberToString(secondEnd)}ms"'
            : null);

RuntimeError invalidKeyframes() => RuntimeError(AnimationsRuntimeErrorCode.invalidKeyframes,
    ngDevModeEnabled ? 'keyframes() must be placed inside of a call to animate()' : null);

RuntimeError invalidOffset() => RuntimeError(AnimationsRuntimeErrorCode.invalidOffset,
    ngDevModeEnabled ? 'Please ensure that all keyframe offsets are between 0 and 1' : null);

RuntimeError keyframeOffsetsOutOfOrder() => RuntimeError(AnimationsRuntimeErrorCode.keyframeOffsetsOutOfOrder,
    ngDevModeEnabled ? 'Please ensure that all keyframe offsets are in order' : null);

RuntimeError keyframesMissingOffsets() => RuntimeError(AnimationsRuntimeErrorCode.keyframesMissingOffsets,
    ngDevModeEnabled ? 'Not all style() steps within the declared keyframes() contain offsets' : null);

RuntimeError invalidStagger() => RuntimeError(AnimationsRuntimeErrorCode.invalidStagger,
    ngDevModeEnabled ? 'stagger() can only be used inside of query()' : null);

RuntimeError invalidQuery(String selector) => RuntimeError(
    AnimationsRuntimeErrorCode.invalidQuery,
    ngDevModeEnabled
        ? '`query("$selector")` returned zero elements. (Use `query("$selector", { optional: true })` if you wish '
            'to allow this.)'
        : null);

RuntimeError invalidExpression(String expr) => RuntimeError(AnimationsRuntimeErrorCode.invalidExpression,
    ngDevModeEnabled ? 'The provided transition expression "$expr" is not supported' : null);

RuntimeError invalidTransitionAlias(String alias) => RuntimeError(AnimationsRuntimeErrorCode.invalidTransitionAlias,
    ngDevModeEnabled ? 'The transition alias value "$alias" is not supported' : null);

RuntimeError validationFailed(List<RuntimeError> errors) => RuntimeError(AnimationsRuntimeErrorCode.validationFailed,
    ngDevModeEnabled ? 'animation validation failed:\n${_messages(errors, '\n')}' : null);

RuntimeError buildingFailed(List<RuntimeError> errors) => RuntimeError(AnimationsRuntimeErrorCode.buildingFailed,
    ngDevModeEnabled ? 'animation building failed:\n${_messages(errors, '\n')}' : null);

RuntimeError triggerBuildFailed(String name, List<RuntimeError> errors) => RuntimeError(
    AnimationsRuntimeErrorCode.triggerBuildFailed,
    ngDevModeEnabled
        ? 'The animation trigger "$name" has failed to build due to the following errors:\n - '
            '${_messages(errors, '\n - ')}'
        : null);

RuntimeError animationFailed(List<RuntimeError> errors) => RuntimeError(
    AnimationsRuntimeErrorCode.animationFailed,
    ngDevModeEnabled
        ? 'Unable to animate due to the following errors:$_lineStart${_messages(errors, _lineStart)}'
        : null);

RuntimeError registerFailed(List<RuntimeError> errors) => RuntimeError(AnimationsRuntimeErrorCode.registrationFailed,
    ngDevModeEnabled ? 'Unable to build the animation due to the following errors: ${_messages(errors, '\n')}' : null);

RuntimeError missingOrDestroyedAnimation() => RuntimeError(AnimationsRuntimeErrorCode.missingOrDestroyedAnimation,
    ngDevModeEnabled ? "The requested animation doesn't exist or has already been destroyed" : null);

RuntimeError createAnimationFailed(List<RuntimeError> errors) => RuntimeError(
    AnimationsRuntimeErrorCode.createAnimationFailed,
    ngDevModeEnabled ? 'Unable to create the animation due to the following errors:${_messages(errors, '\n')}' : null);

RuntimeError missingPlayer(String id) => RuntimeError(AnimationsRuntimeErrorCode.missingPlayer,
    ngDevModeEnabled ? 'Unable to find the timeline player referenced by $id' : null);

RuntimeError missingTrigger(String phase, String name) => RuntimeError(
    AnimationsRuntimeErrorCode.missingTrigger,
    ngDevModeEnabled
        ? 'Unable to listen on the animation trigger event "$phase" because the animation trigger "$name" '
            "doesn't exist!"
        : null);

RuntimeError missingEvent(String name) => RuntimeError(
    AnimationsRuntimeErrorCode.missingEvent,
    ngDevModeEnabled
        ? 'Unable to listen on the animation trigger "$name" because the provided event is undefined!'
        : null);

RuntimeError unsupportedTriggerEvent(String phase, String name) => RuntimeError(
    AnimationsRuntimeErrorCode.unsupportedTriggerEvent,
    ngDevModeEnabled
        ? 'The provided animation trigger event "$phase" for the animation trigger "$name" is not supported!'
        : null);

RuntimeError unregisteredTrigger(String name) => RuntimeError(AnimationsRuntimeErrorCode.unregisteredTrigger,
    ngDevModeEnabled ? 'The provided animation trigger "$name" has not been registered!' : null);

RuntimeError triggerTransitionsFailed(List<RuntimeError> errors) => RuntimeError(
    AnimationsRuntimeErrorCode.triggerTransitionsFailed,
    ngDevModeEnabled
        ? 'Unable to process animations due to the following failed trigger transitions\n '
            '${_messages(errors, '\n')}'
        : null);

RuntimeError triggerParsingFailed(String name, List<RuntimeError> errors) => RuntimeError(
    AnimationsRuntimeErrorCode.triggerParsingFailed,
    ngDevModeEnabled
        ? 'Animation parsing for the $name trigger have failed:$_lineStart${_messages(errors, _lineStart)}'
        : null);

RuntimeError transitionFailed(String name, List<RuntimeError> errors) => RuntimeError(
    AnimationsRuntimeErrorCode.transitionFailed,
    ngDevModeEnabled ? '@$name has failed due to:\n ${_messages(errors, '\n- ')}' : null);
