// Port of angular/packages/core/test/acceptance/injector_profiler_spec.ts.
//
// The specs about the import paths of NgModules do not apply.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/src/core/debug/framework_injector_profiler.dart';
import 'package:ngx_next/src/core/debug/injector_discovery_utils.dart';
import 'package:ngx_next/src/core/debug/injector_profiler.dart';
import 'package:ngx_next/src/core/view/view.dart' show NodeInjector;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'injector_profiler_acceptance_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;

@Injectable(providedIn: null)
class ServiceA {}

@Injectable(providedIn: null)
class ServiceB {
  final Router router = inject<Router>(Router);
}

@Injectable(providedIn: null)
class ServiceC {
  final ServiceB b = inject<ServiceB>(ServiceB);
}

const InjectionToken<Object> tokenB = InjectionToken<Object>('B'),
    tokenC = InjectionToken<Object>('C'),
    tokenD = InjectionToken<Object>('D'),
    multi = InjectionToken<Object>('multi');

Object createObject() => Object();

@Component(template: 'hello', providers: [ServiceA])
class Injects {
  final ServiceA service = inject<ServiceA>(ServiceA);
  final Injector injector = inject<Injector>(Injector);
}

@Component(template: 'hello', providers: [ServiceA, ValueProvider(tokenB, 0)])
class InjectsWithFlags {
  final ServiceA self = inject<ServiceA>(ServiceA, self: true);
  final Object skipSelf = inject<Object>(tokenB, skipSelf: true);
  final Object? optional = inject<Object?>(tokenC, optional: true);
}

@Component(template: 'hello', providers: [
  ServiceA,
  FactoryProvider(tokenB, createObject),
  ExistingProvider(tokenC, ServiceA),
  ValueProvider(tokenD, 'hello world'),
])
class AllProviders {
  final ServiceA service = inject<ServiceA>(ServiceA);
}

@Component(template: 'hello', providers: [
  FactoryProvider(multi, createObject, multi: true),
  ValueProvider(multi, 'hello world', multi: true),
])
class MultiProviders {
  final List<Object?> values = inject<List<Object?>>(multi);
}

@Injectable()
class RootService {}

@Injectable(providedIn: 'platform')
class PlatformService {}

String helloWorld() => 'hello world';
const InjectionToken<String> rootToken = InjectionToken<String>('root token', factory: helloWorld);
const InjectionToken<String> platformToken =
    InjectionToken<String>('platform token', providedIn: 'platform', factory: helloWorld);

@Component(template: 'hello')
class InjectsProvidedIn {
  final RootService root = inject<RootService>(RootService);
  final PlatformService platform = inject<PlatformService>(PlatformService);
  final String fromRoot = inject<String>(rootToken);
  final String fromPlatform = inject<String>(platformToken);
}

@Component(template: 'hello', viewProviders: [ServiceA])
class ViewProviders {}

@Component(selector: 'item-cmp', template: 'item', providers: [ServiceA])
class Item {
  final Injector injector = inject<Injector>(Injector);
}

abstract class Items {
  final List<int> items = [1, 2, 3];
  Iterable<Item> get children;
}

@Component(template: '<item-cmp *ngFor="let item of items"></item-cmp>', imports: [Item, NgFor], changeDetection: eager)
class NgForItems extends Items {
  @override
  @ViewChildren(Item)
  late QueryList<Item> children;
}

@Component(template: '@for (item of items; track item) { <item-cmp></item-cmp> }', imports: [Item], changeDetection: eager)
class ForItems extends Items {
  @override
  @ViewChildren(Item)
  late QueryList<Item> children;
}

@Directive(selector: '[my-directive]')
class HostInjecting {
  final Object? fromHost = inject<Object?>(tokenD, host: true, optional: true);
  final Injector injector = inject<Injector>(Injector);
}

@Component(selector: 'my-comp-c', template: 'hello')
class Leaf {}

@Component(template: '<my-comp-c my-directive />', imports: [Leaf, HostInjecting])
class Lazy {
  final ServiceA? a = inject<ServiceA?>(ServiceA, optional: true);
  final ServiceC? c = inject<ServiceC?>(ServiceC, skipSelf: true, optional: true);
  final Injector injector = inject<Injector>(Injector, self: true, host: true);
  final Object b = inject<Object>(tokenB);
  final Object fromParent = inject<Object>(tokenC);
  final LazyParent parent = inject<LazyParent>(LazyParent);
  @ViewChild(HostInjecting)
  late HostInjecting directive;
}

@Component(
    template: '<router-outlet />',
    imports: [RouterOutlet],
    providers: [FactoryProvider(tokenC, createObject), ValueProvider(tokenD, 'parent')],
    changeDetection: eager)
class LazyParent {
  final Injector injector = inject<Injector>(Injector);
  @ViewChild(RouterOutlet)
  late RouterOutlet outlet;
  @ViewChild(RouterOutlet, read: ElementRef)
  late ElementRef outletElement;
}

@Component(template: 'hello')
class InjectsChain {
  final ServiceC service = inject<ServiceC>(ServiceC);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  Future<({ComponentFixture<LazyParent> fixture, LazyParent parent, Lazy lazy})> navigateToLazy() async {
    TestBed.configureTestingModule(providers: [
      const ValueProvider(tokenB, '123'),
      provideRouter([
        Route(path: 'lazy', loadComponent: () async => LazyNgDef, providers: [ServiceANgInjectable]),
      ]),
    ]);
    final fixture = TestBed.createComponent(LazyParentNgDef)..detectChanges();
    await TestBed.inject<Router>(Router).navigateByUrl('/lazy');
    fixture.detectChanges();
    final parent = fixture.componentInstance;
    return (fixture: fixture, parent: parent, lazy: parent.outlet.component as Lazy);
  }

  group('the injector profiler', () {
    final injected = <InjectedServiceEvent>[];
    final toCreate = <InjectorToCreateInstanceEvent>[];
    final created = <InjectorCreatedInstanceEvent>[];
    final configured = <ProviderConfiguredEvent>[];

    setUp(() {
      for (final events in [injected, toCreate, created, configured]) {
        events.clear();
      }
      setInjectorProfiler(null);
      setInjectorProfiler((event) {
        switch (event) {
          case InjectedServiceEvent():
            injected.add(event);
          case InjectorToCreateInstanceEvent():
            toCreate.add(event);
          case InjectorCreatedInstanceEvent():
            created.add(event);
          case ProviderConfiguredEvent():
            configured.add(event);
          default:
            fail('Unexpected event: $event');
        }
      });
    });
    tearDown(() => setInjectorProfiler(null));

    InjectedService injectedOf(Object token) => injected.firstWhere((e) => e.service.token == token).service;
    ProviderConfiguredEvent configuredOf(Object token) =>
        configured.firstWhere((e) => e.providerRecord.token == token);

    test('reports a component that injects its provider', () {
      final c = TestBed.createComponent(InjectsNgDef).componentInstance;
      configuredOf(ServiceA);
      final service = injectedOf(ServiceA);
      expect(service.value, same(c.service));
      expect(service.flags!.toJson().values, everyElement(isFalse));
      expect(toCreate.map((e) => e.token), contains(Injects));
      expect(created.map((e) => e.instance), contains(same(c)));
    });

    test('reports the injection flags', () {
      TestBed.configureTestingModule(providers: [const ValueProvider(tokenB, 1)]);
      TestBed.createComponent(InjectsWithFlagsNgDef);
      Iterable<String> flagsOf(Object token) =>
          injectedOf(token).flags!.toJson().entries.where((e) => e.value == true).map((e) => e.key);
      expect(flagsOf(ServiceA), ['self']);
      expect(flagsOf(tokenB), ['skipSelf']);
      expect(injectedOf(tokenB).value, 1);
      expect(flagsOf(tokenC), ['optional']);
    });

    test('reports every kind of provider', () {
      TestBed.createComponent(AllProvidersNgDef);
      Object providerOf(Object token) => configuredOf(token).providerRecord.provider;
      expect(providerOf(ServiceA), ServiceA);
      expect(providerOf(tokenB), isA<FactoryProvider>());
      expect(providerOf(tokenC), isA<ExistingProvider>());
      expect(providerOf(tokenD), isA<ValueProvider>());
    });

    test('reports multi providers', () {
      TestBed.createComponent(MultiProvidersNgDef);
      final providers = configured.where((e) => e.providerRecord.token == multi).map((e) => e.providerRecord.provider);
      expect(providers, [isA<FactoryProvider>(), isA<ValueProvider>()]);
      expect(providers.cast<Provider>().map((p) => p.multi), everyElement(isTrue));
    });

    test('reports the injectables with a providedIn', () {
      TestBed.createComponent(InjectsProvidedInNgDef);
      for (final (token, scope) in [
        (RootService, 'root'),
        (PlatformService, 'platform'),
        (rootToken, 'root'),
        (platformToken, 'platform'),
      ]) {
        expect((configuredOf(token).context.injector! as EnvironmentInjector).scopes, contains(scope),
            reason: '$token');
      }
    });

    test('adds and removes several profilers, each one once', () {
      setInjectorProfiler(null);
      final log = <String>[];
      InjectorProfiler named(String name) => (_) => log.add(name);
      void emit() => emitInjectorToCreateInstanceEvent(ServiceA);
      final first = named('P1');
      final remove = setInjectorProfiler(first), removeAgain = setInjectorProfiler(first);
      final removeSecond = setInjectorProfiler(named('P2'));
      emit();
      expect(log, ['P1', 'P2']);
      remove();
      emit();
      expect(log, ['P1', 'P2', 'P2']);
      removeAgain();
      removeSecond();
      setInjectorProfiler(first);
      setInjectorProfiler(null);
      emit();
      expect(log, hasLength(3));
    });
  });

  group('with the framework profiler', () {
    setUp(setupFrameworkInjectorProfiler);
    tearDown(teardownFrameworkInjectorProfiler);

    test('the resolution path and the metadata of injectors', () async {
      final (:fixture, :parent, :lazy) = await navigateToLazy();
      final path = getInjectorResolutionPath(lazy.injector);
      final route = lazy.injector.get<EnvironmentInjector>(EnvironmentInjector);
      final app = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      expect([for (final injector in path) getInjectorMetadata(injector)!].map((m) => (m.type, m.source)), [
        ('element', lazy.injector.get<ElementRef>(ElementRef).nativeElement),
        ('element', parent.outletElement.nativeElement),
        ('element', fixture.nativeElement),
        ('environment', 'Route: lazy'),
        ('environment', 'DynamicTestModule'),
        ('environment', 'Platform'),
        ('null', null),
      ]);
      expect(path.sublist(3, 5), [route, app]);
      expect((path[5] as EnvironmentInjector).scopes, contains('platform'));
      expect(path.last, same(Injector.nullInjector));
    });

    test('unknown injectors and injectors without a name', () {
      expect(getInjectorMetadata(_CustomInjector()), isNull);
      final metadata = getInjectorMetadata(EnvironmentInjector(const [], Injector.nullInjector))!;
      expect((metadata.type, metadata.source), ('environment', null));
    });

    test('the providers and the view providers of an element', () {
      for (final (def, isViewProvider) in <(ComponentDef<Object?>, bool)>[(InjectsNgDef, false), (ViewProvidersNgDef, true)]) {
        final providers = getInjectorProviders(TestBed.createComponent(def).debugElement.injector);
        final record = providers.singleWhere((p) => p.token == ServiceA);
        expect((record.provider, record.isViewProvider), (ServiceA, isViewProvider));
        expect(providers.map((p) => p.token),
            containsAll([ElementRef, Renderer, ViewContainerRef, DestroyRef, ChangeDetectorRef, Injector]));
      }
    });

    test('the providers of a lazy route', () async {
      final (fixture: _, parent: _, :lazy) = await navigateToLazy();
      final route = lazy.injector.get<EnvironmentInjector>(EnvironmentInjector);
      expect(route.name, startsWith('Route:'));
      final record = getInjectorProviders(route).singleWhere((p) => p.token == ServiceA);
      expect(record.provider, ServiceANgInjectable);
    });

    test('the providers of an injector created manually', () {
      final providers = getInjectorProviders(Injector.create(providers: [ServiceANgInjectable]));
      expect([for (final p in providers) (p.token, p.provider)], [(ServiceA, ServiceANgInjectable)]);
    });

    for (final (where, def) in <(String, ComponentDef<Items>)>[('an ngFor', NgForItemsNgDef), ('a @for', ForItemsNgDef)]) {
      test('the providers of the components rendered by $where', () {
        final items = (TestBed.createComponent(def)..detectChanges()).componentInstance.children;
        expect(items, hasLength(3));
        for (final item in items) {
          final record = getInjectorProviders(item.injector).singleWhere((p) => p.token == ServiceA);
          expect((record.provider, record.isViewProvider), (ServiceA, false));
        }
      });
    }

    test('the dependencies of a component and where they come from', () async {
      final (fixture: _, :parent, :lazy) = await navigateToLazy();
      final route = lazy.injector.get<EnvironmentInjector>(EnvironmentInjector);
      final app = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      final (:instance, :dependencies) = getDependenciesFromInjectable(lazy.injector, Lazy)!;
      expect(instance, same(lazy));
      expect([
        for (final d in dependencies)
          (
            d.token,
            d.value,
            d.providedIn,
            [for (final MapEntry(:key, :value) in d.flags!.toJson().entries) if (value == true) key].join(' '),
          ),
      ], [
        (ServiceA, lazy.a, route, 'optional'),
        (ServiceC, null, null, 'optional skipSelf'),
        (Injector, lazy.injector, lazy.injector, 'self host'),
        (tokenB, '123', app, ''),
        (tokenC, lazy.fromParent, parent.injector, ''),
        (LazyParent, parent, parent.injector, ''),
      ]);
    });

    test('the dependencies of a directive restricted to its host', () async {
      final (fixture: _, parent: _, :lazy) = await navigateToLazy();
      final injector = lazy.directive.injector;
      expect(injector, isA<NodeInjector>());
      final dependencies = getDependenciesFromInjectable(injector, HostInjecting)!.dependencies;
      expect(dependencies.map((d) => d.token), [tokenD, Injector]);
      expect(dependencies.first.flags!.toJson(), {'optional': true, 'self': false, 'skipSelf': false, 'host': true});
      expect(dependencies.first.providedIn, isNull);
    });

    test('the dependencies of dependencies', () {
      TestBed.configureTestingModule(providers: [ServiceBNgInjectable, ServiceCNgInjectable, provideRouter(const [])]);
      final fixture = TestBed.createComponent(InjectsChainNgDef);
      final app = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
      Injector injector = fixture.componentRef.injector;
      Object token = InjectsChain;
      for (final expected in [ServiceC, ServiceB, Router]) {
        final dependency = getDependenciesFromInjectable(injector, token)!.dependencies.singleWhere((d) => d.token == expected);
        expect(dependency.value, same(app.get<Object>(expected)));
        expect(dependency.providedIn, same(app));
        (injector, token) = (dependency.providedIn!, expected);
      }
    });
  });
}

class _CustomInjector implements Injector {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
