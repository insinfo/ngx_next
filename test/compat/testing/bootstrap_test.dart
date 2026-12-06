// Port of ngtest 5.0.0-dev.3 `test/bootstrap_test.dart` (ngx_test
// 9.0.0-dev.2): platform-neutral, the components are created in the default
// host (`<ng-test-bed>`); web_test.dart creates them in a detached element in
// browsers, as the original does.
// Copyright 2016, the Dart project authors. BSD license: see
// lib/src/compat/testing/LICENSE.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/src/compat/testing/bootstrap.dart';
import 'package:ngx_next/testing.dart' show textContentOf;
import 'package:test/test.dart';

import 'bootstrap_test.template.dart' as ng_generated;

Injector noopInjector(Injector i) => i;

void main() {
  test('should create a new component in the DOM', () async {
    final test = await bootstrapForTest<NewComponentInDom>(
      ng_generated.NewComponentInDomNgFactory,
      null,
      noopInjector,
    );
    expect(textContentOf(test.location as Object), contains('Hello World'));
    test.destroy();
  });

  test('should call a synchronous handler before initial load', () async {
    final test = await bootstrapForTest<BeforeChangeDetection>(
      ng_generated.BeforeChangeDetectionNgFactory,
      null,
      noopInjector,
      beforeChangeDetection: (comp) => comp.users.add('Mati'),
    );
    expect(textContentOf(test.location as Object), contains('Hello Mati!'));
    test.destroy();
  });

  test('should call an asynchronous handler before initial load', () async {
    final test = await bootstrapForTest<BeforeChangeDetection>(
      ng_generated.BeforeChangeDetectionNgFactory,
      null,
      noopInjector,
      beforeChangeDetection: (comp) async => comp.users.add('Mati'),
    );
    expect(textContentOf(test.location as Object), contains('Hello Mati!'));
    test.destroy();
  });

  test('should include user-specified providers', () async {
    final test = await bootstrapForTest<AddProviders>(
      ng_generated.AddProvidersNgFactory,
      null,
      (i) => Injector.map({TestService: TestService()}, i),
    );
    var instance = test.instance;
    expect(instance._testService, isNotNull);
    test.destroy();
  });

  test('should be able to call injector before component creation', () async {
    TestService? testService;
    final test = await bootstrapForTest<AddProviders>(
        ng_generated.AddProvidersNgFactory, null, (i) => Injector.map({TestService: TestService()}, i),
        beforeComponentCreated: (injector) {
      testService = injector.provideType(TestService);
      testService!.count++;
    }, beforeChangeDetection: (_) {
      if (testService == null) {
        fail('`beforeComponentCreated` should be invoked before'
            ' `beforeChangeDetection`, `testService` should not be null.');
      }
    });
    var instance = test.instance;
    expect(testService, instance._testService);
    expect(testService!.count, 1);
    test.destroy();
  });

  test('should be able to call asynchronous injector before component creation', () async {
    TestService? testService;
    final test = await bootstrapForTest<AddProviders>(
      ng_generated.AddProvidersNgFactory,
      null,
      (i) => Injector.map({TestService: TestService()}, i),
      beforeComponentCreated: (injector) => Future.delayed(Duration(milliseconds: 200), () {}).then((_) {
        testService = injector.provideType(TestService);
        testService!.count++;
      }),
      beforeChangeDetection: (_) {
        if (testService == null) {
          fail('`beforeComponentCreated` should be invoked before'
              ' `beforeChangeDetection`, `testService` should not be null.');
        }
      },
    );
    var instance = test.instance;
    expect(testService, instance._testService);
    expect(testService!.count, 1);
    test.destroy();
  });
}

@Component(
  selector: 'test',
  template: 'Hello World',
)
class NewComponentInDom {}

@Component(
  selector: 'test',
  template: 'Hello {{users.first}}!',
)
class BeforeChangeDetection {
  // This will fail with an NPE if not initialized before change detection.
  final users = <String>[];
}

@Component(
  selector: 'test',
  template: '',
)
class AddProviders {
  final TestService _testService;

  AddProviders(this._testService);
}

@Injectable()
class TestService {
  int count = 0;
}
