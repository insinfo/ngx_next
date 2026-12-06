// Port of ngtest 5.0.0-dev.3 `test/frontend/override_test.dart` (ngx_test
// 9.0.0-dev.2).
// Copyright 2016, the Dart project authors. BSD license: see
// lib/src/compat/testing/LICENSE.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngtest/angular_test.dart';
import 'package:test/test.dart';

import 'override_test.template.dart' as ng;

void main() {
  tearDown(disposeAnyRunningTest);

  test('should support overriding providers', () async {
    final fixture = await NgTestBed<TestViewComponent>(ng.TestViewComponentNgFactory).create();
    expect(fixture.text, 'Hello World');
  });
}

@Component(
  selector: 'view-comp',
  providers: [DataService],
  template: '{{value}}',
)
class ViewComponent implements OnInit {
  final DataService _service;

  String? value;

  ViewComponent(this._service);

  @override
  Future<String> ngOnInit() async => value = await _service.fetch();
}

@Component(
  selector: 'test-view-comp',
  directives: [
    OverrideDirective,
    ViewComponent,
  ],
  template: '<view-comp override></view-comp>',
)
class TestViewComponent {}

@Directive(
  selector: '[override]',
  providers: [
    Provider(DataService, useClass: FakeDataService),
  ],
)
class OverrideDirective {}

@Injectable()
class DataService {
  Future<String> fetch() => throw UnimplementedError();
}

@Injectable()
class FakeDataService implements DataService {
  @override
  Future<String> fetch() async => 'Hello World';
}
