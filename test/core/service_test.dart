// Port of angular/packages/core/test/acceptance/service_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'service_test.ngx.dart';

@Service()
class MyService {
  MyService();
  String get value => 'MyService';
}

@Component(template: '')
class MyComp {
  final service = inject<MyService>(MyService);
}

@Service(factory: alternate)
class WithFactory {
  WithFactory() : value = 'WithFactory';
  WithFactory.of(this.value);
  final String value;
}

WithFactory alternate() => WithFactory.of('alternate');

@Service(autoProvided: true, factory: WithStaticFactory.create)
class WithStaticFactory {
  WithStaticFactory._(this.value);
  final String value;

  static WithStaticFactory create() => WithStaticFactory._('alternate');
}

const token = InjectionToken<String>('token');

@Service(factory: injected)
class WithDependency {
  WithDependency.of(this.value);
  final String value;
}

WithDependency injected() => WithDependency.of(inject<String>(token));

@Service(autoProvided: false)
class NotProvided {
  final String value = 'initial';
}

class Provided implements NotProvided {
  @override
  String get value => 'provided';
}

@Service()
class Alternate implements MyService, WithFactory {
  @override
  String get value => 'Alternate';
}

@Component(selector: 'my-child', template: '')
class Child {
  final service = inject<MyService>(MyService);
  final withFactory = inject<WithFactory>(WithFactory);
}

@Component(
  template: '<my-child/>',
  imports: [Child],
  providers: [ClassProvider(MyService, Alternate.new), ClassProvider(WithFactory, Alternate.new)],
)
class Overriding {
  final child = viewChild.required<Child>(Child);
}

@Service()
class Destroyed implements OnDestroy {
  static int calls = 0;

  @override
  void ngOnDestroy() => calls++;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('a service is provided in the application', () {
    final fixture = TestBed.createComponent(MyCompNgDef);
    expect(fixture.componentInstance.service.value, 'MyService');
    expect(TestBed.inject<MyService>(MyService), same(fixture.componentInstance.service));
  });

  test('a factory creates another instance', () {
    expect(TestBed.inject<WithFactory>(WithFactory).value, 'alternate');
    expect(TestBed.inject<WithStaticFactory>(WithStaticFactory).value, 'alternate');
  });

  test('a factory injects its dependencies', () {
    TestBed.configureTestingModule(providers: [const ValueProvider(token, 'injected')]);
    expect(TestBed.inject<WithDependency>(WithDependency).value, 'injected');
  });

  test('a service is not provided with autoProvided: false', () {
    expect(() => TestBed.inject<NotProvided>(NotProvided), throwsA(predicate((e) => '$e'.contains('NotProvided'))));
    TestBed.resetTestingModule();
    TestBed.configureTestingModule(providers: [const ClassProvider(NotProvided, Provided.new)]);
    expect(TestBed.inject<NotProvided>(NotProvided).value, 'provided');
  });

  test('services are overridden by providers', () {
    final fixture = TestBed.createComponent(OverridingNgDef)..detectChanges();
    final child = fixture.componentInstance.child();
    expect((child.service.value, child.withFactory.value), ('Alternate', 'Alternate'));
  });

  test('services are destroyed', () {
    TestBed.inject<Destroyed>(Destroyed);
    expect(Destroyed.calls, 0);
    TestBed.resetTestingModule();
    expect(Destroyed.calls, 1);
  });
}
