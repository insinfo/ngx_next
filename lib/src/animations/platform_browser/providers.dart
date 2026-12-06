// Port of angular/packages/platform-browser/animations/src/providers.ts and
// of `provideAnimations()` / `provideNoopAnimations()` (module.ts).
import '../../core/animation/interfaces.dart' show ANIMATION_MODULE_TYPE;
import '../../core/application_ref.dart' show DOCUMENT, PLATFORM_ID;
import '../../core/di/injector.dart';
import '../../core/render/renderer.dart';
import '../../core/zone/ng_zone.dart' show NgZone;
import '../browser/dsl/style_normalization/animation_style_normalizer.dart';
import '../browser/dsl/style_normalization/web_animations_style_normalizer.dart';
import '../browser/render/animation_driver.dart';
import '../browser/render/animation_engine_next.dart';
import '../browser/render/animation_renderer.dart';
import '../browser/render/web_animations/create_driver.dart';

/// The animation engine of an application: flushed when the application
/// is destroyed (Angular's `InjectableAnimationEngine`).
class InjectableAnimationEngine extends AnimationEngine implements OnDestroy {
  InjectableAnimationEngine(Object doc, AnimationDriver driver, AnimationStyleNormalizer normalizer)
      : super(doc, driver, normalizer);

  @override
  void ngOnDestroy() => flush();
}

/// Whether the application renders on the server (Angular's
/// `ngServerMode`): animations never run there.
bool _serverMode() => inject<String?>(PLATFORM_ID, optional: true) == 'server';

AnimationStyleNormalizer _instantiateDefaultStyleNormalizer() => WebAnimationsStyleNormalizer();

/// The animation renderer factory, wrapping the platform renderer (Angular's
/// `instantiateRendererFactory`).
Renderer _instantiateRendererFactory() => AnimationRendererFactory(
    inject<Renderer>(PLATFORM_RENDERER), inject<AnimationEngine>(AnimationEngine), inject<NgZone>(NgZone));

AnimationEngine _instantiateEngine() => InjectableAnimationEngine(inject<Object>(DOCUMENT),
    inject<AnimationDriver>(AnimationDriver), inject<AnimationStyleNormalizer>(AnimationStyleNormalizer));

const List<Provider> _sharedAnimationProviders = [
  FactoryProvider(AnimationStyleNormalizer, _instantiateDefaultStyleNormalizer),
  FactoryProvider(AnimationEngine, _instantiateEngine),
  FactoryProvider(Renderer, _instantiateRendererFactory),
];

AnimationDriver _browserAnimationDriver() => _serverMode() ? NoopAnimationDriver() : createWebAnimationsDriver();

String _browserAnimationModuleType() => _serverMode() ? 'NoopAnimations' : 'BrowserAnimations';

/// The providers of `provideAnimations()` (Angular's
/// `BROWSER_ANIMATIONS_PROVIDERS`).
const List<Provider> BROWSER_ANIMATIONS_PROVIDERS = [
  // The server check happens in the factories, when the platform is known.
  FactoryProvider(AnimationDriver, _browserAnimationDriver),
  FactoryProvider(ANIMATION_MODULE_TYPE, _browserAnimationModuleType),
  ..._sharedAnimationProviders,
];

/// The providers of `provideNoopAnimations()` (Angular's
/// `BROWSER_NOOP_ANIMATIONS_PROVIDERS`).
const List<Provider> BROWSER_NOOP_ANIMATIONS_PROVIDERS = [
  FactoryProvider(AnimationDriver, NoopAnimationDriver.new),
  ValueProvider(ANIMATION_MODULE_TYPE, 'NoopAnimations'),
  ..._sharedAnimationProviders,
];

/// Returns the set of dependency-injection providers to enable animations
/// in an application (legacy `@trigger` animations of
/// `package:ngx_next/animations.dart`). On the server, animations are
/// switched to no-op.
///
/// ```dart
/// bootstrapApplication(RootComponent, providers: [provideAnimations()]);
/// ```
List<Provider> provideAnimations() => List<Provider>.of(BROWSER_ANIMATIONS_PROVIDERS);

/// Returns the set of dependency-injection providers to disable animations
/// in an application: triggers run their state changes and callbacks
/// without animating.
List<Provider> provideNoopAnimations() => List<Provider>.of(BROWSER_NOOP_ANIMATIONS_PROVIDERS);
