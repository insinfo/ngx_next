// The debugging functions of the AngularDart compatibility layer.
import 'package:ngx_next/compat/ngdart/angular.dart';
import 'package:ngx_next/core.dart' as ngx show ExpressionChangedAfterItHasBeenCheckedError;
import 'package:ngx_next/testing.dart' show TestBed, registerTestBedHooks;
import 'package:test/test.dart';

import 'debugging_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  tearDown(() => debugCheckBindings(false));

  final throwsChanged = throwsA(isA<ngx.ExpressionChangedAfterItHasBeenCheckedError>());

  test('debugCheckBindings checks the objects too', () {
    TestBed.createComponent(ng.FreshNgDef).detectChanges();
    debugCheckBindings();
    expect(() => TestBed.createComponent(ng.FreshNgDef).detectChanges(), throwsChanged);
    debugCheckBindings(false);
    TestBed.createComponent(ng.FreshNgDef).detectChanges();
  });

  test('debugCheckBindings accepts the same object, and equal strings', () {
    debugCheckBindings();
    final fixture = TestBed.createComponent(ng.StableNgDef)..detectChanges();
    expect(fixture.componentInstance.child!.value, same(fixture.componentInstance.object));
    expect(fixture.componentInstance.child!.text, 'a1');
  });

  test('the extensions call the members', () {
    final ref = _Ref();
    // ignore_for_file: deprecated_member_use_from_same_package
    DeprecatedChangeDetectorRef(ref).detach();
    DeprecatedChangeDetectorRef(ref).reattach();
    DeprecatedDetectChanges(ref).detectChanges();
    expect(ref.log, ['detach', 'reattach', 'detectChanges']);
  });
}

class _Ref implements ChangeDetectorRef {
  final List<String> log = [];
  @override
  void detach() => log.add('detach');
  @override
  void reattach() => log.add('reattach');
  @override
  void detectChanges() => log.add('detectChanges');
  @override
  void markForCheck() {}
  @override
  void checkNoChanges() {}
}

@Component(selector: 'child', template: '')
class Child {
  @Input()
  Object? value;
  @Input()
  String? text;
}

@Component(selector: 'fresh', template: '<child [value]="object"></child>', directives: [Child])
class Fresh {
  Object get object => Object();
}

@Component(selector: 'stable', template: '<child [value]="object" [text]="text"></child>', directives: [Child])
class Stable {
  final object = Object();
  int n = 1;
  String get text => 'a$n';

  @ViewChild(Child)
  Child? child;
}
