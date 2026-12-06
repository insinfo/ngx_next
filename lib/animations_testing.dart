/// Test support for animations: the mock animation driver of legacy
/// animations (Angular's `@angular/animations/browser/testing`) and a
/// deterministic platform for `animate.enter` / `animate.leave` on the
/// server DOM.
library;

export 'src/animations/browser/testing/mock_animation_driver.dart' show MockAnimationDriver, MockAnimationPlayer;
export 'src/core/animation/node_animations.dart' show resetAnimationRuntimeSupportForTests;
export 'src/core/animation/platform.dart'
    show
        ElementAnimationTiming,
        NativeAnimationEvent,
        NativeAnimationPlatform,
        NativeElementAnimationState,
        SimpleNativeAnimationEvent;
export 'src/core/animation/testing.dart' show MockNativeAnimationPlatform;
