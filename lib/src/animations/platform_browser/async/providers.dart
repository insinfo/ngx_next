// Port of angular/packages/platform-browser/animations/async/src/providers.ts.
import '../../../core/animation/interfaces.dart' show ANIMATION_MODULE_TYPE;
import '../../../core/application_ref.dart' show DOCUMENT, PLATFORM_ID;
import '../../../core/di/injector.dart';
import '../../../core/render/renderer.dart';
import '../../../core/zone/ng_zone.dart' show NgZone;
import 'async_animation_renderer.dart';

/// Returns the set of dependency-injection providers to enable animations
/// in an application, loading the animation code lazily (a deferred
/// library) when the first component with animations is rendered.
///
/// [type] is `'animations'` (Web Animations) or `'noop'` (no animation,
/// like `provideNoopAnimations()`). On the server animations are switched
/// to no-op.
///
/// ```dart
/// bootstrapApplication(RootComponent, providers: [provideAnimationsAsync()]);
/// ```
EnvironmentProviders provideAnimationsAsync([String type = 'animations']) {
  if (type != 'animations' && type != 'noop') {
    throw ArgumentError.value(type, 'type', "must be 'animations' or 'noop'");
  }
  String effectiveType() => inject<String?>(PLATFORM_ID, optional: true) == 'server' ? 'noop' : type;
  return EnvironmentProviders([
    FactoryProvider(
        Renderer,
        () => AsyncAnimationRendererFactory(
            inject<Object>(DOCUMENT), inject<Renderer>(PLATFORM_RENDERER), inject<NgZone>(NgZone), effectiveType())),
    FactoryProvider(ANIMATION_MODULE_TYPE, () => effectiveType() == 'noop' ? 'NoopAnimations' : 'BrowserAnimations'),
  ]);
}
