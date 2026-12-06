// Port of ngtest 5.0.0-dev.3 `test/frontend/bed_lifecycle_test.dart` (ngx_test
// 9.0.0-dev.2), platform-neutral: the component is created in the default
// host (web_test.dart creates it in a given host element in browsers, as the
// original does).
// Copyright 2016, the Dart project authors. BSD license: see
// lib/src/compat/testing/LICENSE.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/compat/ngtest/angular_test.dart';
import 'package:ngx_next/src/testing/debug_element.dart' show activeTestRenderer;
import 'package:ngx_next/testing.dart' show tagNameOf, textContentOf;
import 'package:test/test.dart';

import 'bed_lifecycle_test.template.dart' as ng;

void main() {
  tearDown(disposeAnyRunningTest);

  test('should render, update, and destroy a component', () async {
    // We are going to verify that the document has a new node created (our
    // component) in the test bed's host, the node is updated (after change
    // detection), and after destroying the test the host has been removed.
    final testBed = NgTestBed<AngularLifecycle>(
      ng.AngularLifecycleNgFactory,
    );
    final NgTestFixture<AngularLifecycle> fixture = await testBed.create();
    final root = fixture.rootElement as Object;
    final host = activeTestRenderer.parentOf(root)!;
    expect(tagNameOf(host), 'ng-test-bed');
    expect(tagNameOf(activeTestRenderer.parentOf(host)!), 'body');
    expect(textContentOf(host), isEmpty);
    await fixture.update((c) => c.value = 'New value');
    expect(textContentOf(host), equals('New value'));
    await fixture.dispose();
    expect(activeTestRenderer.parentOf(host), isNull);
  });

  test('should invoke ngAfterChanges, then ngOnInit', () async {
    final NgTestFixture<NgAfterChangesInitOrder> fixture = await NgTestBed<NgAfterChangesInitOrder>(
      ng.NgAfterChangesInitOrderNgFactory,
    ).create(
      beforeChangeDetection: (NgAfterChangesInitOrder root) => root.name = 'Hello',
    );
    expect(
      fixture.assertOnlyInstance.child!.events,
      ['AfterChanges:name=Hello', 'OnInit'],
    );
  });

  test(
      'should invoke ngAfterChanges with asynchronous beforeChangeDetection,'
      ' then ngOnInit', () async {
    final NgTestFixture<NgAfterChangesInitOrder> fixture = await NgTestBed<NgAfterChangesInitOrder>(
      ng.NgAfterChangesInitOrderNgFactory,
    ).create(
      beforeChangeDetection: (NgAfterChangesInitOrder root) async => root.name = 'Hello',
    );
    expect(
      fixture.assertOnlyInstance.child!.events,
      ['AfterChanges:name=Hello', 'OnInit'],
    );
  });
}

@Component(
  selector: 'test',
  template: '{{value}}',
)
class AngularLifecycle {
  String value = '';
}

@Component(
  selector: 'test',
  directives: [ChildWithLifeCycles],
  template: '<child [name]="name"></child>',
)
class NgAfterChangesInitOrder {
  String? name;

  @ViewChild(ChildWithLifeCycles)
  ChildWithLifeCycles? child;
}

@Component(
  selector: 'child',
  template: '',
  visibility: Visibility.all,
)
class ChildWithLifeCycles implements AfterChanges, OnInit {
  final events = <String>[];

  @Input()
  String? name = '';

  @override
  void ngAfterChanges() {
    events.add('AfterChanges:name=$name');
  }

  @override
  void ngOnInit() {
    events.add('OnInit');
  }
}
