// Host listeners that return `false` prevent the default action of the DOM
// event, as template listeners do (Angular's `wrapListener` applies to both:
// `if (result === false) event.preventDefault()`). NgForm and
// FormGroupDirective rely on it (`onSubmit` returns false) so a submit does
// not reload the page, and RouterLink so a click on an `<a routerLink>` does
// not navigate the browser away. Found by the e2e forms app: submitting a
// form reloaded the page.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

class TestEvent implements DomEvent {
  TestEvent(this.type);

  @override
  final String type;

  @override
  DomEventTarget? get target => null;

  @override
  DomEventTarget? get currentTarget => null;

  @override
  String? get key => null;

  @override
  String? get code => null;

  @override
  bool get altKey => false;

  @override
  bool get ctrlKey => false;

  @override
  bool get metaKey => false;

  @override
  bool get shiftKey => false;

  @override
  num? get clientX => null;

  @override
  num? get clientY => null;

  @override
  int? get button => 0;

  bool _prevented = false;

  @override
  void preventDefault() => _prevented = true;

  @override
  void stopPropagation() {}

  @override
  bool get defaultPrevented => _prevented;

  @override
  Object get native => this;
}

void main() {
  tearDown(TestBed.resetTestingModule);

  bool prevented(ComponentFixture<Object?> fixture, String selector, String type) {
    final event = TestEvent(type);
    fixture.debugElement.query(By.css(selector))!.triggerEventHandler(type, event);
    return event.defaultPrevented;
  }

  test('a host listener returning false prevents the default action', () {
    final fixture = TestBed.createComponent(HostListenerAppNgDef)..detectChanges();
    expect(prevented(fixture, '#host-false', 'click'), isTrue);
  });

  test('a @HostListener method returning false prevents the default action', () {
    final fixture = TestBed.createComponent(HostListenerAppNgDef)..detectChanges();
    expect(prevented(fixture, '#listener-false', 'click'), isTrue);
  });

  test('host listeners returning true or nothing keep the default action', () {
    final fixture = TestBed.createComponent(HostListenerAppNgDef)..detectChanges();
    expect(prevented(fixture, '#host-true', 'click'), isFalse);
    expect(prevented(fixture, '#host-true', 'keydown'), isFalse);
  });

  test('a template listener whose expression is false prevents the default action', () {
    final fixture = TestBed.createComponent(HostListenerAppNgDef)..detectChanges();
    expect(prevented(fixture, '#tpl-call-false', 'click'), isTrue);
    expect(prevented(fixture, '#tpl-literal-false', 'click'), isTrue);
    expect(prevented(fixture, '#tpl-assign-false', 'click'), isTrue);
    expect(fixture.componentInstance.flag, isFalse);
    // `flag` is false now.
    expect(prevented(fixture, '#tpl-member-false', 'click'), isTrue);
    expect(prevented(fixture, '#tpl-call-true', 'click'), isFalse);
    expect(prevented(fixture, '#tpl-call-void', 'click'), isFalse);
    expect(fixture.componentInstance.clicks, 1);
    // Statements run in order; only a single expression's value counts.
    expect(prevented(fixture, '#tpl-chain', 'click'), isFalse);
    expect(fixture.componentInstance.clicks, 2);
  });

  test('submitting an NgForm or a FormGroupDirective form does not reload the page', () {
    final fixture = TestBed.createComponent(HostListenerAppNgDef)..detectChanges();
    expect(prevented(fixture, '#ng-form', 'submit'), isTrue);
    expect(prevented(fixture, '#group-form', 'submit'), isTrue);
    expect(fixture.componentInstance.submits, 2);
  });
}
