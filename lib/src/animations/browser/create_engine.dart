// Port of angular/packages/animations/browser/src/create_engine.ts.
import 'dsl/style_normalization/animation_style_normalizer.dart';
import 'dsl/style_normalization/web_animations_style_normalizer.dart';
import 'render/animation_driver.dart';
import 'render/animation_engine_next.dart';
import 'render/web_animations/create_driver.dart';

/// Creates the animation engine of `provideAnimationsAsync()`: Web
/// Animations ([type] `'animations'`) or no-op (`'noop'`) on [doc].
AnimationEngine createEngine(String type, Object doc) {
  if (type == 'noop') {
    return AnimationEngine(doc, NoopAnimationDriver(), NoopAnimationStyleNormalizer());
  }
  return AnimationEngine(doc, createWebAnimationsDriver(), WebAnimationsStyleNormalizer());
}
