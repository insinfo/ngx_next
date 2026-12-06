// Port of ngtest 5.0.0-dev.3 `test/frontend/stabilizer_test.dart` (ngx_test
// 9.0.0-dev.2).
// Copyright 2016, the Dart project authors. BSD license: see
// lib/src/compat/testing/LICENSE.
import 'dart:async';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngtest/angular_test.dart';
import 'package:ngx_next/src/compat/testing/errors.dart';
import 'package:test/test.dart';

import 'stabilizer_test.template.dart' as template;

void main() {
  test('should throw error when stabilization threshold is exceeded', () async {
    final testBed = NgTestBed<WillNeverStabilizeComponent>(template.WillNeverStabilizeComponentNgFactory);
    expect(testBed.create, throwsA(TypeMatcher<WillNeverStabilizeError>()));
  }, skip: 'b/140626607 (skipped in ngtest)');
}

@Component(
  selector: 'test',
  template: '',
)
class WillNeverStabilizeComponent implements DoCheck {
  @override
  void ngDoCheck() {
    // This creates an infinite change detection loop.
    scheduleMicrotask(() {});
  }
}
