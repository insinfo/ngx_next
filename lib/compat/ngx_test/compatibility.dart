/// AngularDart compatibility: replaces `package:ngx_test/compatibility.dart`,
/// the additional API to be used when migrating existing code to `ngx_test`.
///
/// It is **highly recommended** not to use this and only stick to
/// `ngx_test.dart` for any new code.
library;

export '../../src/compat/testing/fixture.dart' show injectFromFixture;
