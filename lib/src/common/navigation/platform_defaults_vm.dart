// Default PlatformNavigation outside of the browser (VM, server-side
// rendering).
import 'platform_navigation.dart';

/// There is no Navigation API outside of a browser.
PlatformNavigation createDefaultPlatformNavigation() =>
    throw UnsupportedError('PlatformNavigation is only available in browsers.');

/// Whether the platform supports `precommitHandler`.
bool defaultPrecommitHandlerSupported() => false;
