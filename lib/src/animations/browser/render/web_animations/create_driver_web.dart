// Browser side of create_driver.dart.
import '../animation_driver.dart';
import 'web_animations_driver.dart';

AnimationDriver createPlatformAnimationDriver() => WebAnimationsDriver();

const bool webAnimationsSupported = true;
