/// Testing utilities (port of `@angular/core/testing` and the testing
/// platforms of `@angular/platform-browser/testing` /
/// `@angular/platform-server/testing`).
///
/// ```dart
/// import 'package:ngx_next/testing.dart';
/// import 'package:test/test.dart';
///
/// import 'hello.ngx.dart';
///
/// void main() {
///   registerTestBedHooks(setUp, tearDown);
///
///   test('greets', () {
///     final fixture = TestBed.createComponent(HelloNgDef);
///     fixture.detectChanges();
///     expect(textContentOf(fixture.nativeElement), contains('Hello'));
///   });
/// }
/// ```
///
/// Tests run in the VM against the server DOM (`dart test`) and in browsers
/// against the page's DOM (`dart test -p chrome`).
library;

export 'src/core/defer/defer.dart' show DeferBlockState, DeferBlockBehavior;
export 'src/testing/component_fixture.dart';
export 'src/testing/debug_element.dart' show DebugNode, DebugElement, DebugEventListener, DebugPredicate, By, getDebugNode, asNativeElements;
export 'src/testing/defer_fixture.dart' show DeferBlockFixture;
export 'src/testing/dom_helpers.dart';
export 'src/testing/fake_async.dart'
    show fakeAsync, tick, flush, flushMicrotasks, discardPeriodicTasks, resetFakeAsyncZone, isInFakeAsyncZone;
export 'src/testing/platform_default.dart' if (dart.library.js_interop) 'src/testing/platform_default_web.dart';
export 'src/testing/server_test_platform.dart' show ServerTestPlatform, platformServerTesting, TestServerRenderer, TestDomEvent;
export 'src/testing/test_bed.dart';
export 'src/testing/test_bed_common.dart';
export 'src/testing/test_platform.dart';
export 'src/testing/wait_for_async.dart';
