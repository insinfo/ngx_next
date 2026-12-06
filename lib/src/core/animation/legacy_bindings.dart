// Template support of the legacy `@angular/animations` bindings: the
// `(@trigger.start)` / `(@trigger.done)` listeners. `[@trigger]` and
// `[@.disabled]` are plain `renderer.setProperty` calls with the `@` name,
// which the animation renderer intercepts (Angular's `ɵɵproperty` /
// `ɵɵsyntheticHostProperty` with a synthetic name).
import '../../animations/animation_event.dart';
import '../render/renderer.dart';
import '../view/view.dart';

/// Registers `(@trigger.phase)="handler($event)"` on [target] with
/// [renderer] (Angular's `ɵɵlistener('@trigger.phase', ...)`, which the
/// animation renderer routes to the animation engine). [name] is the
/// `@`-prefixed event name. The handler marks [view] dirty like other
/// template listeners; the listener is removed when [view] is destroyed.
void listenLegacyAnimation(
    View view, Renderer renderer, Object target, String name, void Function(AnimationEvent event) handler) {
  final listener = view.wrapListener<AnimationEvent>(handler, name);
  view.addCleanup(renderer.listenAnimation(target, name, (Object event) => listener(event as AnimationEvent)));
}
