// Default PlatformNavigation in the browser.
import 'browser_platform_navigation.dart';
import 'platform_navigation.dart';

/// The platform's [PlatformNavigation]: `window.navigation`.
PlatformNavigation createDefaultPlatformNavigation() => BrowserPlatformNavigation();

/// Whether the browser supports `precommitHandler`.
bool defaultPrecommitHandlerSupported() => browserSupportsPrecommitHandler();
