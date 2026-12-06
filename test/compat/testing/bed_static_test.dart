// Port of ngtest 5.0.0-dev.3 `test/frontend/bed_static_test.dart` (ngx_test
// 9.0.0-dev.2).
// Copyright 2016, the Dart project authors. BSD license: see
// lib/src/compat/testing/LICENSE.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngtest/angular_test.dart';
import 'package:test/test.dart';

import 'bed_static_test.template.dart' as ng_generated;

void main() {
  tearDown(disposeAnyRunningTest);

  test('should create a component with a ComponentFactory', () async {
    final testBed = NgTestBed<ExampleComp>(
      ng_generated.ExampleCompNgFactory,
      rootInjector: mathInjector,
    );
    final NgTestFixture<ExampleComp> fixture = await testBed.create();
    expect(fixture.text, '0');
    await fixture.update((comp) => comp
      ..a = 1
      ..b = 2);
    expect(fixture.text, '3');
  });
}

@GenerateInjector([
  Provider(MathService),
])
final InjectorFactory mathInjector = ng_generated.mathInjector$Injector;

class MathService {
  num add(num a, num b) => a + b;
}

@Component(
  selector: 'example',
  template: '{{math.add(a, b)}}',
)
class ExampleComp {
  final MathService math;

  var a = 0;
  var b = 0;

  ExampleComp(this.math);
}
