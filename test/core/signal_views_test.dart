// Port of angular/packages/core/test/acceptance/
// change_detection_signals_in_zones_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement, SNode;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'signal_views_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;
const onPush = ChangeDetectionStrategy.onPush;

/// Counts the checks of a template.
abstract class Checks {
  int checks = 0;
  String check() {
    checks++;
    return '';
  }
}

late WritableSignal<String> shared, sharedB;
late WritableSignal<int> counter;

@Component(template: "{{ show() ? name() + ' aged ' + age().toString() : 'anonymous' }}", changeDetection: eager)
class StaleDependencies {
  final WritableSignal<String> name = signal('John');
  final WritableSignal<int> age = signal(25);
  final WritableSignal<bool> show = signal(true);
}

@Component(selector: 'check-always', template: '{{ value() }}', changeDetection: eager)
class CheckAlways {
  final WritableSignal<String> value = shared;
}

@Component(template: '<check-always />', imports: [CheckAlways], changeDetection: onPush)
class OnPushOfCheckAlways {}

bool updateDuringCheck = false;

@Component(selector: 'b-comp', template: '{{ value() }}', changeDetection: eager)
class UpdatesAnother implements AfterViewChecked {
  final WritableSignal<String> value = sharedB;
  @override
  void ngAfterViewChecked() {
    if (updateDuringCheck) shared.set('new');
  }
}

@Component(template: '<check-always />-<b-comp />', imports: [CheckAlways, UpdatesAnother], changeDetection: eager)
class UntilNoneDirty {}

int incrementUntil = 0;

@Component(selector: 'incrementing-child', template: '', changeDetection: eager)
class Incrementing implements DoCheck {
  @override
  void ngDoCheck() {
    if (counter() < incrementUntil) counter.update((v) => v + 1);
  }
}

@Component(template: '{{ value() }}<incrementing-child />', imports: [Incrementing], changeDetection: eager)
class UntilRootClean {
  final WritableSignal<int> value = counter;
}

@Component(template: '{{ value() }}', changeDetection: eager)
class IncrementsOnInit implements OnInit {
  final WritableSignal<int> value = counter;
  @override
  void ngOnInit() => value.update((v) => v + 1);
}

// ----- OnPush -----

@Component(template: '{{ value() }}{{ check() }}', changeDetection: onPush)
class OnPushCmp extends Checks {
  final WritableSignal<String> value = signal('initial');
}

class Box {
  Box(this.value);
  final String value;
}

@Component(template: '{{ memo() }}{{ check() }}', changeDetection: onPush)
class Memo extends Checks {
  final WritableSignal<Box> value = signal(Box('initial'));
  late final Signal<String> memo = computed(() => value().value);
}

@Component(selector: 'reads-in-constructor', template: 'child', changeDetection: onPush)
class ReadsInConstructor {
  ReadsInConstructor() {
    shared();
  }
}

@Component(selector: 'reads-in-input', template: '{{ text }}', changeDetection: onPush)
class ReadsInInput {
  String text = '';
  @Input()
  set value(String value) => text = '${shared()}:$value';
}

@Component(selector: 'reads-in-query', template: '<div #el>child</div>', changeDetection: onPush)
class ReadsInQuery {
  Object? el;
  @ViewChild('el')
  set query(Object? result) {
    shared();
    el = result;
  }
}

@Component(
    template: '{{ check() }}<ng-template [ngIf]="true"><reads-in-constructor /></ng-template>',
    imports: [NgIf, ReadsInConstructor],
    changeDetection: onPush)
class ParentOfConstructor extends Checks {}

@Component(
    template: '{{ check() }}<ng-template [ngIf]="true"><reads-in-input value="input" /></ng-template>',
    imports: [NgIf, ReadsInInput],
    changeDetection: onPush)
class ParentOfInput extends Checks {}

@Component(
    template: '{{ check() }}<ng-template [ngIf]="true"><reads-in-query /></ng-template>',
    imports: [NgIf, ReadsInQuery],
    changeDetection: onPush)
class ParentOfQuery extends Checks {}

@Component(selector: 'blue-child', template: '{{ check() }}', host: {'[class.blue]': 'blue()'}, changeDetection: onPush)
class BlueChild extends Checks {
  final WritableSignal<bool> blue = signal(false);
}

@Component(selector: 'blue-parent', template: '<blue-child /> {{ value() }}', imports: [BlueChild], changeDetection: onPush)
class BlueParent {
  final WritableSignal<String> value = signal('initial');
  @ViewChild(BlueChild)
  late BlueChild child;
}

@Component(template: '<blue-parent />', imports: [BlueParent], changeDetection: onPush)
class BlueApp {
  @ViewChild(BlueParent)
  late BlueParent parent;
}

@Directive(selector: '[increments]')
class Increments implements OnInit {
  @override
  void ngOnInit() => counter.update((v) => v + 1);
}

@Component(template: "{{ value() }}<i increments></i>{{ 'after' }}", imports: [Increments], changeDetection: onPush)
class WritesInTheMiddle {
  final WritableSignal<int> value = counter;
}

@Component(template: '{{ value() }}<i increments></i>', imports: [Increments], changeDetection: onPush)
class WritesAtTheEnd {
  final WritableSignal<int> value = counter;
}

@Component(template: '{{ loading() }}', changeDetection: onPush)
class WritesAfterViewInit implements AfterViewInit {
  final WritableSignal<bool> loading = signal(true);
  @override
  void ngAfterViewInit() => loading.set(false);
}

@Component(template: '{{ value() }}{{ check() }}', changeDetection: onPush)
class AlwaysEqual extends Checks {
  final WritableSignal<String> value = signal('initial', equal: (a, b) => true);
}

// ----- embedded views -----

@Component(template: '@if (true) {}{{ value() }}', changeDetection: onPush)
class ReadAfterControlFlow {
  final WritableSignal<String> value = signal('initial');
}

@Component(template: '<ng-template #template></ng-template>{{ create(template) }}{{ value() }}', changeDetection: onPush)
class ReadAfterCreation {
  final WritableSignal<String> value = signal('initial');
  final ViewContainerRef vcr = inject<ViewContainerRef>(ViewContainerRef);
  String create(TemplateRef<Object?> template) {
    vcr.createEmbeddedView(template, null);
    return '';
  }
}

@Component(template: '''
<i *ngIf="true">{{ value() }}</i><i *ngFor="let i of [1, 2]">{{ value() }}</i>
<i *ngIf="true"><i *ngIf="true"><i *ngIf="true">{{ value() }}</i></i></i>
''', imports: [NgIf, NgFor], changeDetection: onPush)
class Embedded {
  final WritableSignal<String> value = signal('initial');
}

@Component(template: '{{ value() }}<i *ngIf="true">{{ check() }}</i>', imports: [NgIf], changeDetection: onPush)
class EmbeddedChecks extends Checks {
  final WritableSignal<String> value = signal('initial');
}

@Component(template: '<ng-template #template>{{ value() }}</ng-template>', changeDetection: onPush)
class DirectlyChecked {
  final WritableSignal<String> value = signal('initial');
  final ElementRef<Object> element = inject<ElementRef<Object>>(ElementRef);
  @ViewChild('template', read: TemplateRef)
  late TemplateRef<Object?> template;
  @ViewChild('template', read: ViewContainerRef)
  late ViewContainerRef vcr;
}

@Component(selector: 'signal-component', template: '{{ value() }}', changeDetection: eager)
class SignalComponent implements AfterViewChecked {
  final WritableSignal<String> value = signal('initial');
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int viewChecked = 0;
  @override
  void ngAfterViewChecked() => viewChecked++;
}

@Component(template: '<signal-component />{{ check() }}', imports: [SignalComponent], changeDetection: onPush)
class OnPushParent extends Checks {
  @ViewChild(SignalComponent)
  late SignalComponent child;
}

@Component(selector: 'sets-on-init', template: '', changeDetection: onPush)
class SetsOnInit implements OnInit {
  @override
  void ngOnInit() => counter.set(2);
}

@Component(template: '{{ value() }}<sets-on-init />', imports: [SetsOnInit], changeDetection: onPush)
class RefreshedRoot {
  final WritableSignal<int> value = counter;
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
}

late Signal<int> doubled;

@Component(selector: 'doubled-child', template: '{{ value() }}', changeDetection: onPush)
class DoubledChild {
  final Signal<int> value = doubled;
}

@Component(template: '|{{ value() }}|<doubled-child />|', imports: [DoubledChild], changeDetection: onPush)
class Doubled {
  final Signal<int> value = doubled;
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  setUp(() {
    TestBed.configureTestingModule(providers: [provideZoneChangeDetection()]);
    shared = signal('initial');
    sharedB = signal('initial');
    counter = signal(0);
    updateDuringCheck = false;
    incrementUntil = 0;
  });

  ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();
  String text(ComponentFixture<Object?> fixture) =>
      (fixture.nativeElement as SElement).textContent.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Checks [fixture] after [change].
  void after(ComponentFixture<Object?> fixture, void Function() change, String expected) {
    change();
    fixture.detectChanges();
    expect(text(fixture), expected);
  }

  group('eager components', () {
    test('drop the dependencies they no longer read', () {
      final fixture = create(StaleDependenciesNgDef);
      final c = fixture.componentInstance;
      expect(text(fixture), 'John aged 25');
      after(fixture, () => c.show.set(false), 'anonymous');
      after(fixture, () => c.name.set('Bob'), 'anonymous');
      after(fixture, () => c.show.set(true), 'Bob aged 25');
    });

    test('are refreshed under a clean OnPush parent', () {
      final fixture = create(OnPushOfCheckAlwaysNgDef);
      expect(text(fixture), 'initial');
      after(fixture, () => shared.set('new'), 'new');
    });

    test('are refreshed until none is dirty', () {
      final fixture = create(UntilNoneDirtyNgDef);
      expect(text(fixture), 'initial-initial');
      after(fixture, () => sharedB.set('new'), 'initial-new');
      updateDuringCheck = true;
      after(fixture, () => sharedB.set('newer'), 'new-newer');
    });

    test('refresh the root view until it is clean, or too many times', () {
      final fixture = create(UntilRootCleanNgDef);
      expect(text(fixture), '0');
      after(fixture, () => incrementUntil = 10, '10');
      incrementUntil = 1 << 30;
      expect(fixture.detectChanges, throwsA(predicate((e) => '$e'.contains('Infinite'))));
      incrementUntil = 0;
    });

    test('refresh the views of the application until they are clean', () {
      final fixtures = [for (var i = 0; i < 2; i++) TestBed.createComponent(IncrementsOnInitNgDef)];
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      for (final fixture in fixtures) {
        app.attachView(fixture.componentRef.hostView);
      }
      app.tick();
      expect(fixtures.map(text), ['2', '2']);
    });
  });

  group('OnPush components', () {
    test('are checked when a signal they read changes', () {
      final fixture = create(OnPushCmpNgDef);
      final c = fixture.componentInstance;
      after(fixture, () {}, 'initial');
      expect(c.checks, 1);
      after(fixture, () => c.value.set('new'), 'new');
      expect(c.checks, 2);
    });

    test('are not checked when a computed gives the same value', () {
      final fixture = create(MemoNgDef);
      final c = fixture.componentInstance;
      after(fixture, () => c.value.set(Box('initial')), 'initial');
      expect(c.checks, 1);
      after(fixture, () => c.value.set(Box('new')), 'new');
      expect(c.checks, 2);
    });

    test('are not checked when a signal is set to an equal value', () {
      final fixture = create(AlwaysEqualNgDef);
      after(fixture, () => fixture.componentInstance.value.set('new'), 'initial');
      expect(fixture.componentInstance.checks, 1);
    });

    for (final (where, def, expected) in <(String, ComponentDef<Checks>, String)>[
      ('constructor', ParentOfConstructorNgDef, 'child'),
      ('input', ParentOfInputNgDef, 'initial:input'),
      ('query setter', ParentOfQueryNgDef, 'child'),
    ]) {
      test('do not depend on the signals read in the $where of a child', () {
        final fixture = create(def);
        expect((text(fixture), fixture.componentInstance.checks), (expected, 1));
        after(fixture, () => shared.set('new'), expected);
        expect(fixture.componentInstance.checks, 1);
      });
    }

    test('are not checked for their host bindings, as a root or a child', () {
      final root = create(BlueChildNgDef);
      final app = create(BlueAppNgDef);
      for (final (fixture, child) in [
        (root, root.componentInstance),
        (app, app.componentInstance.parent.child),
      ]) {
        expect(outerHtmlOf(fixture.nativeElement), isNot(contains('blue"')));
        child.blue.set(true);
        fixture.detectChanges();
        expect(outerHtmlOf(fixture.nativeElement), contains('class="blue"'));
        expect(child.checks, 1);
      }
      after(app, () => app.componentInstance.parent.value.set('new'), 'new');
      app.componentInstance.parent.child.blue.set(false);
      app.detectChanges();
      expect(outerHtmlOf(app.nativeElement), isNot(contains('class="blue"')));
    });

    test('are checked again when a signal is written during the check', () {
      expect(text(create(WritesInTheMiddleNgDef)), '1after');
      counter.set(0);
      expect(text(create(WritesAtTheEndNgDef)), '1');
      expect(text(create(WritesAfterViewInitNgDef)), 'false');
    });

    test('are checked again when their own detectChanges finds them changed', () {
      counter.set(1);
      final fixture = TestBed.createComponent(RefreshedRootNgDef);
      fixture.componentInstance.cdr.detectChanges();
      expect(text(fixture), '2');
    });
  });

  group('embedded views', () {
    test('created before a signal is read do not take its dependency', () {
      final flow = create(ReadAfterControlFlowNgDef);
      after(flow, () => flow.componentInstance.value.set('new'), 'new');
      final created = create(ReadAfterCreationNgDef);
      after(created, () => created.componentInstance.value.set('new'), 'new');
    });

    test('are refreshed, one, many or nested', () {
      final fixture = create(EmbeddedNgDef);
      after(fixture, () => fixture.componentInstance.value.set('new'), 'newnewnewnew');
    });

    test('are refreshed with their component', () {
      final fixture = create(EmbeddedChecksNgDef);
      expect(fixture.componentInstance.checks, 1);
      after(fixture, () => fixture.componentInstance.value.set('new'), 'new');
      expect(fixture.componentInstance.checks, 2);
    });

    for (final attached in [true, false]) {
      test('follow their signals when checked directly ${attached ? 'after' : 'before'} their insertion', () {
        final fixture = TestBed.createComponent(DirectlyCheckedNgDef);
        final app = TestBed.inject<ApplicationRef>(ApplicationRef)..attachView(fixture.componentRef.hostView);
        app.tick();
        final c = fixture.componentInstance;
        final EmbeddedViewRef<Object?> view;
        if (attached) {
          view = c.vcr.createEmbeddedView(c.template, null);
        } else {
          view = c.template.createEmbeddedView(null);
          (c.element.nativeElement as SElement).appendChild(view.rootNodes.first as SNode);
        }
        view.detectChanges();
        expect(text(fixture), 'initial');
        if (!attached) c.vcr.insert(view);
        c.value.set('new');
        app.tick();
        expect(text(fixture), 'new');
      });
    }
  });

  group('under a clean OnPush parent, a child', () {
    late ComponentFixture<OnPushParent> fixture;
    late SignalComponent child;
    setUp(() {
      fixture = create(OnPushParentNgDef);
      child = fixture.componentInstance.child;
    });

    test('is refreshed alone', () {
      expect((fixture.componentInstance.checks, child.viewChecked), (1, 1));
      after(fixture, () => child.value.set('new'), 'new');
      // The view hooks are run by the parent, which is not checked.
      expect((fixture.componentInstance.checks, child.viewChecked), (1, 1));
    });

    test('is not refreshed while detached', () {
      after(fixture, () {
        child.value.set('new');
        child.cdr.detach();
      }, 'initial');
      after(fixture, () => child.cdr.reattach(), 'new');
    });
  });

  test('destroying the view tree releases the signals', () {
    var computations = 0;
    counter.set(1);
    doubled = computed(() {
      computations++;
      return counter() * 2;
    });
    final fixture = create(DoubledNgDef);
    expect(text(fixture), '|2|2|');
    after(fixture, () => counter.set(2), '|4|4|');
    final node = doubled as ReactiveNode;
    expect(node.consumers, isNotNull);
    fixture.destroy();
    expect(node.consumers, isNull);
    final before = computations;
    counter.set(3);
    expect(computations, before);
  });
}
