// Port of angular/packages/animations/browser/test/shared.ts.
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_ast.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_ast_builder.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_trigger.dart';
import 'package:ngx_next/src/animations/browser/dsl/style_normalization/animation_style_normalizer.dart';
import 'package:ngx_next/src/animations/browser/error_helpers.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/browser/warning_helpers.dart';
import 'package:ngx_next/src/animations/errors.dart';
import 'package:test/test.dart';

AnimationTrigger makeTrigger(String name, List<AnimationMetadata> steps, [bool skipErrors = false]) {
  final driver = MockAnimationDriver();
  final errors = <RuntimeError>[];
  final warnings = <String>[];
  final triggerData = trigger(name, steps);
  final triggerAst = buildAnimationAst(driver, triggerData, errors, warnings) as TriggerAst;
  if (!skipErrors && errors.isNotEmpty) {
    throw triggerParsingFailed(name, errors);
  }
  if (warnings.isNotEmpty) {
    triggerParsingWarnings(name, warnings);
  }
  return buildTrigger(name, triggerAst, const NoopAnimationStyleNormalizer());
}

/// Jasmine's `toThrowError(/pattern/)`: the thrown object's string form
/// (Angular's `err.message`) matches [pattern].
Matcher throwsErrorMatching(Pattern pattern) =>
    throwsA(isA<Object>().having((e) => e.toString(), 'message', matches(pattern)));
