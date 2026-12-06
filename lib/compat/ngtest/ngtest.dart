/// AngularDart compatibility: replaces `package:ngtest/ngtest.dart` (and
/// `package:ngtest/angular_test.dart`).
///
/// [NgTestBed] creates an AngularDart component (from its
/// `<Name>NgFactory`, in the `.template.dart` library the ngx compiler
/// generates) as the root of a test application, and [NgTestFixture] updates
/// it and waits until it is stable, as ngtest does. Tests run in the VM
/// against the server DOM (`dart test`) and in browsers against the page
/// (`dart test -p chrome`), like the tests of ngx_next's `TestBed`.
///
/// DOM values (`NgTestFixture.rootElement`, the `host` of [NgTestBed]) are
/// `dynamic`: the test platform's elements (`dart:html` or `package:web`
/// elements in browsers). `package:ngx_next/compat/ngx_test/ngx_test.dart`
/// types them as `package:web` elements in browsers.
library;

export '../../src/compat/testing/frontend.dart'
    show
        composeStabilizers,
        disposeAnyRunningTest,
        FakeTimeNgZoneStabilizer,
        NgTestBed,
        NgTestFixture,
        NgTestStabilizerFactory,
        NgTestStabilizer,
        RealTimeNgZoneStabilizer,
        TestAlreadyRunningError,
        TimerHookZone;
