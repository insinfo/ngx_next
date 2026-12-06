// Ported from ngtest 5.0.0-dev.3 `lib/src/errors/` (generic_type_missing.dart,
// test_already_running.dart, will_never_stabilize.dart).
// Copyright 2016, the Dart project authors. BSD license: see the LICENSE file
// in this directory.
library;

/// This operation is not allowed without specifying a generic type parameter.
class GenericTypeMissingError extends Error {
  final String? message;

  GenericTypeMissingError([this.message]);

  @override
  String toString() {
    if (message == null) {
      return 'Generic type required';
    }
    return 'Generic type required: $message';
  }
}

/// Another `NgTestFixture` is still running.
class TestAlreadyRunningError extends Error {
  @override
  String toString() {
    return ''
        'Another instance of an `NgTestFixture` is still executing!\n\n'
        'NgTestBed supports *one* test executing at a time to avoid timing '
        'conflicts or stability issues related to sharing a browser DOM.\n\n'
        'When you are done with a test, make sure to dispose fixtures:\n'
        '  tearDown(() => disposeAnyRunningTest())\n\n'
        'NOTE: `disposeAnyRunningTest` returns a Future that must complete '
        '*before* executing another test - `tearDown` handles this for you '
        'if returned like the example above.';
  }
}

/// Operation to stabilize the DOM during a test failed.
class WillNeverStabilizeError extends Error {
  final int threshold;

  WillNeverStabilizeError(this.threshold);

  @override
  String toString() => 'Failed to stabilize after $threshold attempts';
}
