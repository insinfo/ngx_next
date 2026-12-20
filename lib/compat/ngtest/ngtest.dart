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
/// `dart:html` `Element`s in browsers compiled with `dart:html` (dart2js,
/// DDC), as in ngtest, and `dynamic` elsewhere (the server DOM's elements in
/// the VM). `package:ngx_next/compat/ngx_test/ngx_test.dart` types them as
/// `package:web` elements.
library;

export '../../src/compat/testing/frontend.dart'
    // The platforms with `dart:html`, whose types it exports: not dart2wasm,
    // which has `dart.library.js_interop`.
    // ignore: deprecated_web_configuration
    if (dart.library.html) '../../src/compat/testing/html.dart' show NgTestBed, NgTestFixture;
export '../../src/compat/testing/frontend.dart'
    show
        composeStabilizers,
        disposeAnyRunningTest,
        FakeTimeNgZoneStabilizer,
        NgTestStabilizerFactory,
        NgTestStabilizer,
        RealTimeNgZoneStabilizer,
        TestAlreadyRunningError,
        TimerHookZone;
