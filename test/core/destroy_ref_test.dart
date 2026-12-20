// Port of the node injector part of
// angular/packages/core/test/acceptance/destroy_ref_spec.ts (see
// providers_test.dart for environment injectors).
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'destroy_ref_test.ngx.dart';

final List<String> log = [];

void _onDestroy(String name) => inject<DestroyRef>(DestroyRef).onDestroy(() => log.add(name));

@Component(template: '')
class Simple {
  final DestroyRef destroyRef = inject<DestroyRef>(DestroyRef);
}

@Directive(selector: '[withCleanup]')
class WithCleanup {
  WithCleanup() {
    _onDestroy('directive');
  }
}

@Component(template: '<div withCleanup></div><button (click)="noop()"></button>', imports: [WithCleanup])
class WithListener {
  void noop() {}
}

@Component(
    template: '<ng-template [ngIf]="show()"><div withCleanup></div></ng-template>', imports: [WithCleanup, NgIf])
class InTemplate {
  final show = signal(true);
}

@Component(selector: 'child', template: '')
class Child {
  Child() {
    _onDestroy('child');
  }
}

@Component(template: '<child *ngIf="showChild()"></child>', imports: [Child, NgIf])
class Parent {
  final showChild = signal(true);
}

@Pipe('order')
class OrderPipe implements PipeTransform, OnDestroy {
  OrderPipe() {
    _onDestroy('pipe ref');
  }
  String transform(String value) => value;
  @override
  void ngOnDestroy() => log.add('pipe');
}

@Injectable()
class OrderService implements OnDestroy {
  OrderService() {
    _onDestroy('service ref');
  }
  @override
  void ngOnDestroy() => log.add('service');
}

@Component(selector: 'order-child', template: '{{ "a" | order }}', imports: [OrderPipe], providers: [OrderService])
class OrderChild implements OnDestroy {
  OrderChild() {
    inject<OrderService>(OrderService);
    _onDestroy('child ref');
  }
  @override
  void ngOnDestroy() => log.add('child');
}

@Component(template: '<order-child/>', imports: [OrderChild])
class OrderParent implements OnDestroy {
  OrderParent() {
    _onDestroy('parent ref');
  }
  @override
  void ngOnDestroy() => log.add('parent');
}

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(log.clear);

  test('should inject cleanup context in components', () {
    final fixture = TestBed.createComponent(SimpleNgDef);
    fixture.componentInstance.destroyRef.onDestroy(() => log.add('destroyed'));
    expect(log, isEmpty);
    expect(fixture.componentInstance.destroyRef.destroyed, isFalse);
    fixture.componentRef.destroy();
    expect(log, ['destroyed']);
    expect(fixture.componentInstance.destroyRef.destroyed, isTrue);
  });

  test('should allow using cleanup context with views that store cleanup internally', () {
    final fixture = TestBed.createComponent(WithListenerNgDef)..detectChanges();
    expect(log, isEmpty);
    fixture.componentRef.destroy();
    expect(log, ['directive']);
  });

  test('should scope destroy context to a view level', () {
    final fixture = TestBed.createComponent(InTemplateNgDef)..detectChanges();
    expect(log, isEmpty);
    fixture.componentInstance.show.set(false);
    fixture.detectChanges();
    expect(log, ['directive']);
  });

  test('can inject into a child component', () {
    final fixture = TestBed.createComponent(ParentNgDef)..detectChanges();
    expect(log, isEmpty);
    fixture.componentInstance.showChild.set(false);
    fixture.detectChanges();
    expect(log, ['child']);
  });

  test('should allow removal of view-scoped destroy callbacks', () {
    final fixture = TestBed.createComponent(SimpleNgDef);
    final unregister = fixture.componentInstance.destroyRef.onDestroy(() => log.add('destroyed'));
    unregister();
    fixture.componentRef.destroy();
    expect(log, isEmpty);
  });

  test('should removal single destroy callback if many identical ones are registered', () {
    final fixture = TestBed.createComponent(SimpleNgDef);
    void callback() => log.add('destroyed');
    final ref = fixture.componentInstance.destroyRef;
    ref.onDestroy(callback);
    ref.onDestroy(callback);
    final unregister = ref.onDestroy(callback);
    unregister();
    fixture.componentRef.destroy();
    expect(log, ['destroyed', 'destroyed']);
  });

  test('should throw when trying to register destroy callback on destroyed LView', () {
    final fixture = TestBed.createComponent(SimpleNgDef);
    final ref = fixture.componentInstance.destroyRef;
    fixture.componentRef.destroy();
    expect(() => ref.onDestroy(() {}),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'NG0911: View has already been destroyed.')));
  });

  test('should allow unregistration while destroying', () {
    final fixture = TestBed.createComponent(SimpleNgDef);
    final ref = fixture.componentInstance.destroyRef;
    late final void Function() unregister;
    unregister = ref.onDestroy(() {
      log.add('first');
      unregister();
    });
    ref.onDestroy(() => log.add('second'));
    fixture.componentRef.destroy();
    expect(log, ['first', 'second']);
  });

  // Not in Angular's spec: the DestroyRef of a component is the one of the
  // view declaring it, whose `ngOnDestroy` hooks run first.
  test('runs the callbacks of a component after its ngOnDestroy', () {
    final fixture = TestBed.createComponent(OrderParentNgDef)..detectChanges();
    fixture.componentRef.destroy();
    expect(log, ['pipe', 'pipe ref', 'service', 'child', 'service ref', 'child ref', 'parent', 'parent ref']);
  });
}
