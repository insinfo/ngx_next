// Port of ngtest 5.0.0-dev.3 `test/frontend/compatibility_test.dart` (ngx_test
// 9.0.0-dev.2), platform-neutral: the component is created in the default
// host, whose text is checked instead of the given host's (web_test.dart
// covers given hosts in browsers).
// Copyright 2016, the Dart project authors. BSD license: see
// lib/src/compat/testing/LICENSE.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngtest/angular_test.dart';
import 'package:ngx_next/compat/ngtest/compatibility.dart';
import 'package:ngx_next/src/testing/debug_element.dart' show activeTestRenderer;
import 'package:ngx_next/testing.dart' show textContentOf;
import 'package:test/test.dart';

import 'compatibility_test.template.dart' as ng;

/// The text of the test bed's host (ngtest's test checks a given host's).
String hostText(NgTestFixture<void> fixture) => textContentOf(activeTestRenderer.parentOf(fixture.rootElement as Object)!);

void main() {
  tearDown(disposeAnyRunningTest);

  group('with injector', () {
    late NgTestBed<AngularInjector> testBed;
    TestService? testService;

    setUp(() {
      testService = null;
      testBed = NgTestBed(
        ng.AngularInjectorNgFactory,
        rootInjector: (i) => Injector.map({TestService: TestService()}, i),
      );
    });

    test('should render, update, and destroy a component', () async {
      // We are going to verify that the document has a new node created
      // (our component), the node is updated (after change detection), and
      // after destroying the test the host has been removed.
      final fixture = await testBed.create();
      final host = activeTestRenderer.parentOf(fixture.rootElement as Object)!;
      expect(hostText(fixture), isEmpty);
      testService = injectFromFixture(fixture, TestService);
      await fixture.update((_) => testService!.value = 'New value');
      expect(hostText(fixture), 'New value');
      await fixture.dispose();
      expect(activeTestRenderer.parentOf(host), isNull);
    });
    group('and beforeComponentCreated without error', () {
      test('should handle synchronous fn', () async {
        final fixture = await testBed.create(beforeComponentCreated: (i) {
          testService = i.provideType(TestService);
          testService!.value = 'New value';
        }, beforeChangeDetection: (_) {
          expect(testService, isNotNull);
        });
        expect(hostText(fixture), 'New value');
        await fixture.dispose();
      });

      test('should handle asynchronous fn', () async {
        final fixture = await testBed.create(beforeComponentCreated: (i) async {
          testService = i.provideType(TestService);
          testService!.value = 'New value';
        }, beforeChangeDetection: (_) {
          expect(testService, isNotNull);
        });
        expect(hostText(fixture), 'New value');
        await fixture.dispose();
      });

      test('should handle asynchronous fn with delayed future', () async {
        final fixture = await testBed.create(beforeComponentCreated: (i) async {
          await Future<void>.delayed(Duration(milliseconds: 200));
          testService = i.provideType(TestService);
          testService!.value = 'New value';
        }, beforeChangeDetection: (_) {
          expect(testService, isNotNull);
        });
        expect(hostText(fixture), 'New value');
        await fixture.dispose();
      });
    });

    group('and beforeComponentCreated with error', () {
      test('should handle synchronous fn', () async {
        // ignore: void_checks
        expect(testBed.create(beforeComponentCreated: (_) {
          throw Error();
        }), throwsA(const TypeMatcher<Error>()));
      });

      test('should handle asynchronous fn', () async {
        expect(testBed.create(beforeComponentCreated: (_) async {
          throw Error();
        }), throwsA(const TypeMatcher<Error>()));
      });

      test('should handle asynchronous fn with delayed future', () async {
        expect(testBed.create(beforeComponentCreated: (_) async {
          await Future<void>.delayed(Duration(milliseconds: 200));
          throw Error();
        }), throwsA(const TypeMatcher<Error>()));
      });
    });
  });
}

@Component(
  selector: 'test',
  template: '{{value}}',
)
class AngularInjector {
  final TestService _testService;

  AngularInjector(this._testService);

  String? get value => _testService.value;
}

@Injectable()
class TestService {
  String? value;
}
