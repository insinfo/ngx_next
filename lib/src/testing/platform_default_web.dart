// Default test platform in browsers: the page's DOM.
import 'browser_test_platform.dart';
import 'test_platform.dart';

export 'browser_test_platform.dart' show platformBrowserTesting, BrowserTestPlatform, TestDomRenderer;

/// The test platform TestBed uses when `TestBed.initTestEnvironment` was not
/// called: the server test platform in the VM, the browser one in browsers.
TestPlatform defaultTestPlatform() => const BrowserTestPlatform();
