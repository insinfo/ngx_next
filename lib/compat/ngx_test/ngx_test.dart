/// AngularDart compatibility: replaces `package:ngx_test/ngx_test.dart` (and
/// `package:ngx_test/angular_test.dart`), the `package:web` fork of
/// `package:ngtest`.
///
/// The API of `package:ngx_next/compat/ngtest/ngtest.dart`, typed with
/// `package:web` as in ngx_test: `NgTestFixture.rootElement` is an `Element`
/// and hosts are `Element`s. Like ngx_test, it runs in browsers only
/// (`dart test -p chrome`); tests that do not need the page's DOM can use the
/// platform-neutral `package:ngx_next/compat/ngtest/ngtest.dart` in the VM.
library;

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
export '../../src/compat/testing/web.dart' show NgTestBed, NgTestFixture;
