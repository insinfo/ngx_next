/// The animation engine of legacy animations (Angular's
/// `@angular/animations/browser` and `@angular/platform-browser/animations`):
/// the providers enabling animations in an application, the animation
/// drivers and the animation renderer factory.
///
/// ```dart
/// bootstrapApplication(RootComponent, providers: [provideAnimations()]);
/// ```
library;

export 'src/animations/browser/create_engine.dart' show createEngine;
export 'src/animations/browser/dsl/style_normalization/animation_style_normalizer.dart'
    show AnimationStyleNormalizer, NoopAnimationStyleNormalizer;
export 'src/animations/browser/dsl/style_normalization/web_animations_style_normalizer.dart'
    show WebAnimationsStyleNormalizer;
export 'src/animations/browser/render/animation_dom.dart' show AnimationDom;
export 'src/animations/browser/render/animation_driver.dart' show AnimationDriver, NoopAnimationDriver;
export 'src/animations/browser/render/animation_engine_next.dart' show AnimationEngine;
export 'src/animations/browser/render/animation_renderer.dart' show AnimationRendererFactory;
export 'src/animations/browser/render/renderer.dart'
    show AnimationRenderer, AnimationRendererType, BaseAnimationRenderer, TypedAnimationRenderer;
export 'src/animations/browser/render/web_animations/create_driver.dart'
    show createWebAnimationsDriver, webAnimationsSupported;
export 'src/animations/platform_browser/async/async_animation_renderer.dart'
    show
        ASYNC_ANIMATION_LOADING_SCHEDULER_FN,
        AnimationRendererFactoryLoader,
        AsyncAnimationLoadingScheduler,
        AsyncAnimationRendererFactory,
        DynamicDelegationRenderer;
export 'src/animations/platform_browser/async/providers.dart' show provideAnimationsAsync;
export 'src/animations/platform_browser/providers.dart'
    show
        BROWSER_ANIMATIONS_PROVIDERS,
        BROWSER_NOOP_ANIMATIONS_PROVIDERS,
        InjectableAnimationEngine,
        provideAnimations,
        provideNoopAnimations;
export 'src/core/animation/interfaces.dart' show ANIMATION_MODULE_TYPE;
