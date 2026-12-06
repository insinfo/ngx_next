// Angular's `ɵAnimationRendererType` and the `ɵtype` marker of animation
// renderers, without the animation engine: `AnimationBuilder` checks
// renderers with it.
import '../../players/animation_player.dart';

/// Angular's `ɵAnimationRendererType`.
enum AnimationRendererType {
  /// A renderer of the animation renderer factory.
  regular,

  /// The renderer of `provideAnimationsAsync()`, which delegates to the
  /// animation renderer once the animation code is loaded.
  delegated,
}

/// Implemented by the renderers of the animation renderer factories
/// (Angular's `ɵtype` property).
abstract interface class TypedAnimationRenderer {
  /// Angular's `ɵtype`.
  AnimationRendererType get type;

  /// The players of the animation engine, or null while the engine is not
  /// loaded (`provideAnimationsAsync()`).
  List<AnimationPlayer>? get enginePlayers;
}
