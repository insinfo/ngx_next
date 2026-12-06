// Non-browser side of create_driver.dart.
import '../animation_driver.dart';

AnimationDriver createPlatformAnimationDriver() => NoopAnimationDriver();

const bool webAnimationsSupported = false;
