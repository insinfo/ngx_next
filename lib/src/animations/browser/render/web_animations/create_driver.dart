// Platform-neutral access to the Web Animations driver: the browser gets a
// [WebAnimationsDriver] (package:web), other platforms (the VM, the server)
// a [NoopAnimationDriver], as Angular's `provideAnimations()` does on the
// server.
import '../animation_driver.dart';
import 'create_driver_vm.dart' if (dart.library.js_interop) 'create_driver_web.dart' as impl;

/// The animation driver of `provideAnimations()` for the current platform.
AnimationDriver createWebAnimationsDriver() => impl.createPlatformAnimationDriver();

/// Whether [createWebAnimationsDriver] returns a Web Animations driver.
bool get webAnimationsSupported => impl.webAnimationsSupported;
