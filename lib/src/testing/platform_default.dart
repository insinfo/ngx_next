// Default test platform outside of browsers: the server DOM.
import 'server_test_platform.dart';
import 'test_platform.dart';

/// The test platform TestBed uses when `TestBed.initTestEnvironment` was not
/// called: the server test platform in the VM, the browser one in browsers.
TestPlatform defaultTestPlatform() => const ServerTestPlatform();

/// The browser test platform (Angular's `platformBrowserTesting()`); only
/// available when running in a browser.
TestPlatform platformBrowserTesting() =>
    throw UnsupportedError('platformBrowserTesting() requires a browser (dart test -p chrome).');
