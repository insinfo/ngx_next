// Port of angular/packages/animations/src/errors.ts.
//
// Angular's `new RuntimeError(code, ngDevMode && message)` maps to
// `RuntimeError(code, ngDevModeEnabled ? message : null)` with the shared
// [RuntimeError] of `lib/src/common/errors.dart`.

export '../common/errors.dart' show RuntimeError, formatRuntimeError;

/// The list of error codes used in runtime code of the `animations` package
/// (Angular's `RuntimeErrorCode`). Reserved error code range: 3000-3999.
abstract final class AnimationsRuntimeErrorCode {
  // Invalid values
  static const int invalidTimingValue = 3000;
  static const int invalidStyleParams = 3001;
  static const int invalidStyleValue = 3002;
  static const int invalidParamValue = 3003;
  static const int invalidNodeType = 3004;
  static const int invalidCssUnitValue = 3005;
  static const int invalidTrigger = 3006;
  static const int invalidDefinition = 3007;
  static const int invalidState = 3008;
  static const int invalidProperty = 3009;
  static const int invalidParallelAnimation = 3010;
  static const int invalidKeyframes = 3011;
  static const int invalidOffset = 3012;
  static const int invalidStagger = 3013;
  static const int invalidQuery = 3014;
  static const int invalidExpression = 3015;
  static const int invalidTransitionAlias = 3016;
  // Negative values
  static const int negativeStepValue = 3100;
  static const int negativeDelayValue = 3101;
  // Keyframe offsets
  static const int keyframeOffsetsOutOfOrder = 3200;
  static const int keyframesMissingOffsets = 3202;
  // Missing item
  static const int missingOrDestroyedAnimation = 3300;
  static const int missingPlayer = 3301;
  static const int missingTrigger = 3302;
  static const int missingEvent = 3303;
  // Triggers
  static const int unsupportedTriggerEvent = 3400;
  static const int unregisteredTrigger = 3401;
  static const int triggerTransitionsFailed = 3402;
  static const int triggerParsingFailed = 3403;
  static const int triggerBuildFailed = 3404;
  // Failed processes
  static const int validationFailed = 3500;
  static const int buildingFailed = 3501;
  static const int animationFailed = 3502;
  static const int registrationFailed = 3503;
  static const int createAnimationFailed = 3504;
  static const int transitionFailed = 3505;

  // Animations
  static const int browserAnimationBuilderInjectedWithoutAnimations = 3600;
}
