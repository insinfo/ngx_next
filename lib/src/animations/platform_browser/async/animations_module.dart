// The animation code loaded by `provideAnimationsAsync()` (Angular's
// dynamic `import('@angular/animations/browser')`): imported deferred, so
// the engine, the DSL and the Web Animations driver are compiled into a
// separate part.
import '../../../core/render/renderer.dart';
import '../../../core/zone/ng_zone.dart' show NgZone;
import '../../browser/create_engine.dart';
import '../../browser/render/animation_renderer.dart';

/// Creates the animation engine of [type] (`'animations'` or `'noop'`) and
/// the animation renderer factory over [delegate]. Returns the factory and
/// the function flushing the engine.
({Renderer factory, void Function() flush}) createAnimationRendererFactory(
    String type, Object doc, Renderer delegate, NgZone zone) {
  final engine = createEngine(type, doc);
  return (factory: AnimationRendererFactory(delegate, engine, zone), flush: engine.flush);
}
