// Default PlatformLocation / ViewportScroller in the browser.
import 'browser_platform_location.dart';
import 'browser_viewport_scroller.dart';
import 'platform_location.dart';
import 'viewport_scroller.dart';

/// The platform's [PlatformLocation]: a [BrowserPlatformLocation].
PlatformLocation createDefaultPlatformLocation() => BrowserPlatformLocation();

/// The platform's [ViewportScroller]: a [BrowserViewportScroller].
ViewportScroller createDefaultViewportScroller() => BrowserViewportScroller();
