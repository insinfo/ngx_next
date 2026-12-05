// Default PlatformLocation / ViewportScroller outside of the browser (VM,
// server-side rendering).
import 'platform_location.dart';
import 'server_platform_location.dart';
import 'viewport_scroller.dart';

/// The platform's [PlatformLocation]: a [ServerPlatformLocation] fed from
/// `INITIAL_URL`.
PlatformLocation createDefaultPlatformLocation() => ServerPlatformLocation.fromInjector();

/// The platform's [ViewportScroller]: no scrolling outside of a browser.
ViewportScroller createDefaultViewportScroller() => const NullViewportScroller();
