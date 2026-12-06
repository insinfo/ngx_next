// Port of ngrouter 4.0.0-dev.3 `test/regression/empty_hash_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
//
// ngx_next: a recording [FakePlatformLocation] replaces the mockito mock.
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:test/test.dart';

import '../fake_platform_location.dart';

void main() {
  late LocationStrategy locationStrategy;
  late FakePlatformLocation platformLocation;

  group("empty URL doesn't overwrite query parameters", () {
    setUp(() {
      platformLocation = FakePlatformLocation()
        ..pathname = '/foo'
        ..search = '?bar=baz';
      locationStrategy = HashLocationStrategy(platformLocation, null);
    });

    test('on push', () {
      locationStrategy.pushState(null, '', '', '');
      expect(platformLocation.pushStateCalls, [StateCall(null, '', '/foo?bar=baz')]);
    });

    test('on replace', () {
      locationStrategy.replaceState(null, '', '', '');
      expect(platformLocation.replaceStateCalls, [StateCall(null, '', '/foo?bar=baz')]);
    });
  });
}
