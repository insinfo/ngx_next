// `animate.enter` / `animate.leave` outside the browser: not supported
// (Angular's `areAnimationSupported` is false without `document`).
import 'platform.dart';

class PlatformNativeAnimations extends UnsupportedNativeAnimationPlatform {
  const PlatformNativeAnimations();
}
