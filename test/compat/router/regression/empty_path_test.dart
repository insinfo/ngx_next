// Port of ngrouter 4.0.0-dev.3 `test/regression/empty_path_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/testing.dart';

import '../ng_test_bed.dart';
import 'package:test/test.dart';

import 'empty_path_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  test('navigation to empty path should fail', () async {
    final testBed = NgTestBed<TestComponent>(ng.TestComponentNgDef);
    final testFixture = await testBed.create();
    final router = testFixture.assertOnlyInstance.router;
    final result = await router.navigate('/');
    expect(result, NavigationResult.invalidRoute);
  });
}

@Component(
  selector: 'test',
  template: '',
  providers: routerProvidersTest,
)
class TestComponent {
  final Router router;

  TestComponent(this.router);
}
