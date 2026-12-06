// As in ngdart, only the zone runs the change detection of an AngularDart
// application: `markForCheck` from outside the Angular zone does not
// schedule a check (the ngx_next core's hybrid scheduling would).
import 'dart:async';

import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngtest/angular_test.dart';
import 'package:test/test.dart';

import 'zone_only_test.template.dart' as ng;

@Component(
  selector: 'counter',
  template: '{{ count }}',
  changeDetection: ChangeDetectionStrategy.onPush,
)
class Counter {
  Counter(this.changeDetector);

  final ChangeDetectorRef changeDetector;
  int count = 0;
}

void main() {
  tearDown(disposeAnyRunningTest);

  test('markForCheck outside the zone does not check the application', () async {
    final fixture = await NgTestBed<Counter>(ng.CounterNgFactory).create();
    final counter = fixture.assertOnlyInstance;
    counter
      ..count = 1
      ..changeDetector.markForCheck();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(fixture.text, '0');
    await fixture.update();
    expect(fixture.text, '1');
  });
}
