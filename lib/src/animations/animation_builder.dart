// Port of angular/packages/animations/src/animation_builder.ts: the abstract
// `AnimationBuilder` and `AnimationFactory` classes. The default
// implementation, `BrowserAnimationBuilder`, is in
// browser_animation_builder.dart.
import 'animation_metadata.dart';
import 'players/animation_player.dart';

/// An injectable service that produces an animation sequence programmatically
/// within an Angular component or directive. Provided by the animations
/// providers of the platform.
///
/// ```dart
/// class MyCmp {
///   MyCmp(this._builder);
///   final AnimationBuilder _builder;
///
///   void makeAnimation(Object element) {
///     final myAnimation = _builder.build([
///       style({'width': 0}),
///       animate(1000, style({'width': '100px'})),
///     ]);
///     final player = myAnimation.create(element);
///     player.play();
///   }
/// }
/// ```
abstract class AnimationBuilder {
  const AnimationBuilder();

  /// Builds a factory for producing a defined animation.
  ///
  /// [animation] is a reusable animation definition: an [AnimationMetadata]
  /// or a `List<AnimationMetadata>`. Returns a factory object that can
  /// create a player for the defined animation.
  AnimationFactory build(Object animation);
}

/// A factory object returned from the `AnimationBuilder.build()` method.
abstract class AnimationFactory {
  const AnimationFactory();

  /// Creates an [AnimationPlayer] instance for the reusable animation defined
  /// by the `AnimationBuilder.build()` method that created this factory and
  /// attaches the new player a DOM element.
  ///
  /// [options] can include a time delay and additional developer-defined
  /// parameters.
  AnimationPlayer create(Object element, [AnimationOptions? options]);
}
