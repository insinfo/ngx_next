/// Legacy animations (Angular's `@angular/animations`): the animation DSL
/// used in `@Component(animations: [...])` and bound in templates with
/// `[@trigger]`, `(@trigger.start)` / `(@trigger.done)` and `[@.disabled]`,
/// the players and the [AnimationBuilder].
///
/// Applications enable them with `provideAnimations()`,
/// `provideAnimationsAsync()` or `provideNoopAnimations()` of
/// `package:ngx_next/animations_browser.dart`.
///
/// The `animate.enter` / `animate.leave` template bindings (CSS classes and
/// functions, Angular's native animations) need no provider: see
/// `ANIMATIONS_DISABLED`, `MAX_ANIMATION_TIMEOUT` and
/// `AnimationCallbackEvent` in `package:ngx_next/core.dart`.
library;

export 'src/animations/animation_builder.dart' show AnimationBuilder, AnimationFactory;
export 'src/animations/animation_event.dart' show AnimationEvent;
export 'src/animations/animation_metadata.dart'
    show
        AUTO_STYLE,
        AnimateChildOptions,
        AnimateTimings,
        AnimationAnimateChildMetadata,
        AnimationAnimateMetadata,
        AnimationAnimateRefMetadata,
        AnimationGroupMetadata,
        AnimationKeyframesSequenceMetadata,
        AnimationMetadata,
        AnimationMetadataType,
        AnimationOptions,
        AnimationQueryMetadata,
        AnimationQueryOptions,
        AnimationReferenceMetadata,
        AnimationSequenceMetadata,
        AnimationStaggerMetadata,
        AnimationStateMetadata,
        AnimationStyleMetadata,
        AnimationTransitionMetadata,
        AnimationTriggerMetadata,
        TransitionMatcherFn,
        animate,
        animateChild,
        animation,
        group,
        keyframes,
        query,
        sequence,
        stagger,
        state,
        style,
        transition,
        trigger,
        useAnimation;
export 'src/animations/browser_animation_builder.dart' show BrowserAnimationBuilder;
export 'src/animations/players/animation_group_player.dart' show AnimationGroupPlayer;
export 'src/animations/players/animation_player.dart' show AnimationPlayer, NoopAnimationPlayer;
export 'src/core/animation/interfaces.dart' show ANIMATION_MODULE_TYPE;
