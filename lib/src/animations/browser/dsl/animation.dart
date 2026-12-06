// Port of angular/packages/animations/browser/src/dsl/animation.ts
// (Angular's `ɵAnimation`).
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../animation_metadata.dart';
import '../../errors.dart';
import '../error_helpers.dart';
import '../render/animation_driver.dart';
import '../util.dart';
import '../warning_helpers.dart';
import 'animation_ast.dart';
import 'animation_ast_builder.dart';
import 'animation_timeline_builder.dart';
import 'animation_timeline_instruction.dart';
import 'element_instruction_map.dart';

/// A validated animation (the AST of an [AnimationMetadata] or a
/// `List<AnimationMetadata>`) that builds timeline instructions.
class Animation {
  /// Throws a [RuntimeError] (`validationFailed`) when [input] is invalid.
  Animation(this._driver, Object input) {
    final errors = <RuntimeError>[];
    final warnings = <String>[];
    final ast = buildAnimationAst(_driver, input, errors, warnings);
    if (errors.isNotEmpty) {
      throw validationFailed(errors);
    }
    if (ngDevModeEnabled) {
      if (warnings.isNotEmpty) {
        warnValidation(warnings);
      }
    }
    _animationAst = ast;
  }

  final AnimationDriver _driver;
  late final Ast _animationAst;

  /// [startingStyles] and [destinationStyles] are a [StyleDataMap] or a
  /// `List<StyleDataMap>` (see `normalizeStyles`). Throws a [RuntimeError]
  /// (`buildingFailed`) on errors.
  List<AnimationTimelineInstruction> buildTimelines(
    Object element,
    Object startingStyles,
    Object destinationStyles,
    AnimationOptions options, [
    ElementInstructionMap? subInstructions,
  ]) {
    final start = startingStyles is List ? normalizeStyles(startingStyles) : startingStyles as StyleDataMap;
    final dest = destinationStyles is List ? normalizeStyles(destinationStyles) : destinationStyles as StyleDataMap;
    final errors = <RuntimeError>[];
    subInstructions ??= ElementInstructionMap();
    final result = buildAnimationTimelines(
      _driver,
      element,
      _animationAst,
      ENTER_CLASSNAME,
      LEAVE_CLASSNAME,
      start,
      dest,
      options,
      subInstructions,
      errors,
    );
    if (errors.isNotEmpty) {
      throw buildingFailed(errors);
    }
    return result;
  }
}
