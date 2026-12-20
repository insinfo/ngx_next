// Port of angular/packages/core/test/acceptance/providers_spec.ts,
// destroy_ref_spec.ts, env_injector_standalone_spec.ts and
// pure_function_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'providers_test.ngx.dart';

final log = <Object?>[];

const dirs = InjectionToken<List<Object?>>('dirs');
const services = InjectionToken<List<Object?>>('services');
const numbers = InjectionToken<List<Object?>>('numbers');
const name = InjectionToken<String>('name');
const shared = InjectionToken<Destroyable>('shared');

@Injectable()
class Destroyable implements OnDestroy {
  @override
  void ngOnDestroy() => log.add(this);
}

@Injectable()
class SubDestroyable extends Destroyable {}

@Injectable()
class Other extends Destroyable {}

@Injectable()
class Plain {}

// ----- inheritance -----

@Directive(selector: '[superDir]', providers: [ClassProvider(dirs, SuperDir.new, multi: true)])
class SuperDir {}

@Directive(selector: '[subDir]', providers: [ClassProvider(dirs, SubDir.new, multi: true)])
class SubDir extends SuperDir {}

@Directive(selector: '[otherDir]')
class OtherDir {
  final List<Object?> all = inject<List<Object?>>(dirs);
}

@Component(template: '<div otherDir subDir></div>', changeDetection: ChangeDetectionStrategy.eager, imports: [SubDir, OtherDir])
class Inheritance {
  @ViewChild(OtherDir)
  late OtherDir dir;
}

// ----- destruction -----

@Component(template: '', changeDetection: ChangeDetectionStrategy.eager, providers: [
  SubDestroyable,
  Other,
  ClassProvider(Destroyable, Destroyable.new),
  ExistingProvider(shared, SubDestroyable),
])
class Requested {
  final sub = inject<SubDestroyable>(SubDestroyable);
  final own = inject<Destroyable>(Destroyable);
  final existing = inject<Destroyable>(shared);
}

@Component(selector: 'user-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '')
class UserCmp {
  final service = inject<Destroyable>(Destroyable);
}

@Component(template: '<user-cmp></user-cmp><user-cmp></user-cmp>', providers: [Destroyable], changeDetection: ChangeDetectionStrategy.eager, imports: [UserCmp])
class Twice {}

@Directive(selector: '[dirOne]', providers: [Destroyable, ClassProvider(shared, Other.new)])
class DirOne {
  final service = inject<Destroyable>(Destroyable);
  final other = inject<Destroyable>(shared);
}

@Directive(selector: '[dirTwo]', providers: [Destroyable, ClassProvider(shared, Other.new)])
class DirTwo {
  final service = inject<Destroyable>(Destroyable);
  final other = inject<Destroyable>(shared);
}

@Component(template: '<div dirOne dirTwo></div>', providers: [
  Destroyable,
  ClassProvider(shared, Other.new),
], changeDetection: ChangeDetectionStrategy.eager, imports: [
  DirOne,
  DirTwo,
])
class SameNode {
  final service = inject<Destroyable>(Destroyable);
  final other = inject<Destroyable>(shared);
  @ViewChild(DirOne)
  late DirOne one;
  @ViewChild(DirTwo)
  late DirTwo two;
}

Object makeDestroyable() => Destroyable();

@Component(template: '', changeDetection: ChangeDetectionStrategy.eager, providers: [
  ClassProvider(services, Plain.new, multi: true),
  ClassProvider(services, Destroyable.new, multi: true),
  FactoryProvider(services, makeDestroyable, multi: true),
  ClassProvider(services, Other.new, multi: true),
])
class Multi {
  final all = inject<List<Object?>>(services);
}

@Component(selector: 'provider-cmp', template: '', changeDetection: ChangeDetectionStrategy.eager, providers: [Destroyable])
class ProviderCmp {
  ProviderCmp() {
    inject<DestroyRef>(DestroyRef).onDestroy(() => log.add('component'));
  }
  final service = inject<Destroyable>(Destroyable);
}

@Directive(selector: '[withCleanup]')
class WithCleanup {
  WithCleanup() {
    inject<DestroyRef>(DestroyRef).onDestroy(() => log.add('directive'));
  }
}

@Component(
    template: '<provider-cmp *ngIf="condition()"></provider-cmp>'
        '<ng-template [ngIf]="condition()"><div withCleanup></div></ng-template>',
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [ProviderCmp, WithCleanup, NgIf])
class Conditional {
  final condition = signal(true);
}

// ----- components as services, view providers -----

class MyService {
  final value = 'some value';
}

@Component(selector: 'my-comp', changeDetection: ChangeDetectionStrategy.eager, template: '')
class MyComp {
  final service = inject<MyService>(MyService);
}

@Component(template: '<my-comp></my-comp>', changeDetection: ChangeDetectionStrategy.eager, imports: [MyComp])
class UsesMyComp {
  @ViewChild(MyComp)
  late MyComp cmp;
}

@Component(selector: 'repeated-cmp', changeDetection: ChangeDetectionStrategy.eager, template: '[{{ s }}-{{ n }}]')
class Repeated {
  final s = inject<String>(name);
  final n = inject<List<Object?>>(numbers);
}

@Component(
    template: '{{ s }}-{{ n }}<ng-container *ngFor="let i of [1, 2]"><repeated-cmp/></ng-container>',
    providers: [ValueProvider(numbers, 1, multi: true)],
    viewProviders: [ValueProvider(name, 'foo'), ValueProvider(numbers, 2, multi: true)],
    changeDetection: ChangeDetectionStrategy.eager,
    imports: [Repeated, NgFor])
class ViewProviders {
  final s = inject<String>(name);
  final n = inject<List<Object?>>(numbers);
}

// ----- DestroyRef -----

@Component(changeDetection: ChangeDetectionStrategy.eager, template: '')
class DestroyRefCmp {
  final ref = inject<DestroyRef>(DestroyRef);
}

// ----- pure functions -----

@Directive(selector: '[dir]')
class Dir {
  @Input('dir')
  Object? value;
}

@Component(selector: 'parent-cmp', template: '''<i [dir]="fn(['a', name])"></i>''', changeDetection: ChangeDetectionStrategy.eager, imports: [Dir])
class ParentCmp {
  final name = 'b';
  @ViewChild(Dir)
  late Dir dir;
  List<String> fn(List<String> list) => list..[0] = list[0].toUpperCase();
}

@Component(template: '''
<b [dir]="['a', v[0], 'c']"></b>
<b [dir]="[v[1]]"></b>
<b [dir]="['s', v[0], v[1], v[2], v[3], 'm' + v[4], v[5], v[6], v[7], v[8], 'e']"></b>
<b [dir]="{x: v[0], y: [{z: 0}, {z: v[1]}]}"></b>
<b [dir]="{}"></b><b [dir]="{}"></b><b [dir]="[]"></b><b [dir]="[]"></b>
<b [dir]="{foo: null}"></b><b [dir]="{foo: {}}"></b><b [dir]="{foo: []}"></b>
<b [dir]="{'a': 1, 'b': 2}"></b><b [dir]="{'a&quot;:1,&quot;b': 2}"></b>
<p>{{ ['a', 'b'].length }}|{{ ['a","b'].length }}</p>
<parent-cmp></parent-cmp><parent-cmp></parent-cmp>
''', changeDetection: ChangeDetectionStrategy.eager, imports: [Dir, ParentCmp])
class Literals {
  List<String> v = [for (var i = 0; i < 9; i++) 'v$i'];
  @ViewChildren(Dir)
  late QueryList<Dir> dirs;
  @ViewChildren(ParentCmp)
  late QueryList<ParentCmp> parents;
}

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(log.clear);

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();

  test('providers are not inherited', () {
    expect(create(InheritanceNgDef).componentInstance.dir.all, [isA<SubDir>()]);
  });

  group('ngOnDestroy', () {
    test('of requested providers only, once', () {
      final fixture = create(RequestedNgDef);
      final c = fixture.componentInstance;
      expect(c.existing, same(c.sub));
      fixture.destroy();
      expect(log, unorderedEquals([same(c.sub), same(c.own)]));
      log.clear();
      create(TwiceNgDef).destroy();
      expect(log, hasLength(1));
    });

    test('of providers given several times on a node', () {
      final fixture = create(SameNodeNgDef);
      final c = fixture.componentInstance;
      expect([c.one.service, c.one.other], [same(c.two.service), same(c.two.other)]);
      expect([c.one.service, c.one.other], isNot([same(c.service), same(c.other)]));
      fixture.destroy();
      expect(log, unorderedEquals([same(c.service), same(c.other), same(c.one.service), same(c.one.other)]));
    });

    test('of multi providers, but not of factories', () {
      final fixture = create(MultiNgDef);
      final all = fixture.componentInstance.all;
      expect(all, hasLength(4));
      fixture.destroy();
      expect(log, [same(all[1]), same(all[3])]);
    });

    test('when the view is destroyed', () {
      final fixture = create(ConditionalNgDef);
      expect(log, isEmpty);
      fixture.componentInstance.condition.set(false);
      fixture.detectChanges();
      expect(log, unorderedEquals([isA<Destroyable>(), 'component', 'directive']));
    });
  });

  test('components can be provided', () {
    TestBed.configureTestingModule(providers: [
      FactoryProvider(MyComp, MyComp.new),
      FactoryProvider(MyService, MyService.new),
    ]);
    expect(TestBed.inject<MyComp>(MyComp).service.value, 'some value');
    expect(create(UsesMyCompNgDef).componentInstance.cmp.service.value, 'some value');
  });

  test('view providers', () {
    expect(textContentOf(create(ViewProvidersNgDef).nativeElement), 'foo-[1, 2][foo-[1, 2]][foo-[1, 2]]');
  });

  group('DestroyRef', () {
    void Function() register(DestroyRef ref, Object? value) => ref.onDestroy(() => log.add(value));

    test('of an environment injector', () {
      final injector = createEnvironmentInjector([], TestBed.inject<EnvironmentInjector>(EnvironmentInjector));
      final ref = injector.get<DestroyRef>(DestroyRef);
      void callback() => log.add('same');
      final unregister = ref.onDestroy(callback);
      ref
        ..onDestroy(callback)
        ..onDestroy(callback);
      register(ref, 'removed')();
      register(ref, 'kept');
      unregister();
      injector.destroy();
      expect(log, ['same', 'same', 'kept']);
      expect(() => register(ref, 'late'), throwsA(predicate((e) => '$e'.contains('NG0205'))));
    });

    test('of a view', () {
      final fixture = create(DestroyRefCmpNgDef);
      final ref = fixture.componentInstance.ref;
      void callback() => log.add('same');
      final unregister = ref.onDestroy(callback);
      ref
        ..onDestroy(callback)
        ..onDestroy(callback);
      unregister();
      late void Function() self;
      self = ref.onDestroy(() {
        log.add('first');
        self();
      });
      register(ref, 'second');
      fixture.componentRef.destroy();
      expect(log, ['same', 'same', 'first', 'second']);
      expect(() => register(ref, 'late'), throwsA(predicate((e) => '$e'.contains('NG0911'))));
    });
  });

  test('nested lists of providers', () {
    const a = InjectionToken<String>('a'), b = InjectionToken<String>('b');
    final injector = createEnvironmentInjector([
      ValueProvider(numbers, 1, multi: true),
      ValueProvider(a, 'A'),
      [
        ValueProvider(b, 'B'),
        [ValueProvider(numbers, 2, multi: true)],
      ],
    ], TestBed.inject<EnvironmentInjector>(EnvironmentInjector));
    expect([injector.get<String>(a), injector.get<String>(b), injector.get<List<Object?>>(numbers)], [
      'A',
      'B',
      [1, 2]
    ]);
  });

  test('literals keep their identity until a binding changes', () {
    final fixture = create(LiteralsNgDef);
    final c = fixture.componentInstance;
    List<Object?> values() => [for (final d in c.dirs) d.value];
    List<Object?> expected() => [
          ['a', c.v[0], 'c'],
          [c.v[1]],
          ['s', ...c.v.take(4), 'm${c.v[4]}', ...c.v.skip(5), 'e'],
          {
            'x': c.v[0],
            'y': [
              {'z': 0},
              {'z': c.v[1]}
            ]
          },
          <Object?, Object?>{},
          <Object?, Object?>{},
          <Object?>[],
          <Object?>[],
          {'foo': null},
          {'foo': <Object?, Object?>{}},
          {'foo': <Object?>[]},
          {'a': 1, 'b': 2},
          {'a":1,"b': 2},
        ];
    final first = values();
    expect(first, expected());
    expect([identical(first[4], first[5]), identical(first[6], first[7])], [false, false]);
    expect(querySelectorAll(fixture.nativeElement, 'p').map(textContentOf), ['2|1']);
    final [p1, p2] = c.parents.toList();
    expect([p1.dir.value, p2.dir.value], [
      ['A', 'b'],
      ['A', 'b']
    ]);
    expect(p1.dir.value, isNot(same(p2.dir.value)));

    fixture.detectChanges();
    expect(values(), [for (final v in first) same(v)]);
    c.v = [...c.v]..[4] = 'x';
    fixture.detectChanges();
    expect(values(), expected());
    expect([for (final (i, v) in values().indexed) identical(v, first[i])], [for (var i = 0; i < 13; i++) i != 2]);
    final y = (first[3]! as Map)['y'];
    c.v = [...c.v]..[0] = 'y';
    fixture.detectChanges();
    expect(values(), expected());
    expect((values()[3]! as Map)['y'], same(y));
    (c.dirs.elementAt(6).value! as List).add(1);
    expect(c.dirs.elementAt(7).value, isEmpty);
    c.dirs.first.value = 'not overwritten';
    fixture.detectChanges();
    expect(c.dirs.first.value, 'not overwritten');
    final other = create(LiteralsNgDef).componentInstance;
    expect(other.dirs.elementAt(4).value, isNot(same(c.dirs.elementAt(4).value)));
  });
}
