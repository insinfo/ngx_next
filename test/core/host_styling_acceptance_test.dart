// Port of the cases of angular/packages/core/test/acceptance/
// host_binding_spec.ts ("with synthetic (animations) props") and
// styling_spec.ts (`className`, nested `detectChanges`) that the other tests
// of the package do not cover.
import 'package:ngx_next/animations.dart' hide group;
import 'package:ngx_next/animations_browser.dart' show provideNoopAnimations;
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'host_styling_acceptance_test.ngx.dart';

const eager = ChangeDetectionStrategy.eager;

final List<String> events = [];

// ----- synthetic props -----

@Directive(selector: '[animationPropDir]')
class AnimationPropDir {
  @HostBinding('@myAnimation')
  String myAnimation = 'color';
}

@Component(template: '<div animationPropDir>Some content</div>', animations: [
  trigger('myAnimation', [
    state('color', style({'color': 'red'}))
  ])
], imports: [
  AnimationPropDir
])
class PropOnElement {}

@Component(selector: 'my-comp', template: 'Some content', animations: [
  trigger('myAnimation', [
    state('color', style({'color': 'red'}))
  ])
])
class RedComp {}

@Component(template: '<my-comp animationPropDir></my-comp>', animations: [
  trigger('myAnimation', [
    state('color', style({'color': 'green'}))
  ])
], imports: [
  AnimationPropDir,
  RedComp
])
class PropOnComponent {}

@Component(selector: 'my-comp', template: '<div>Some content</div>', animations: [
  trigger('myAnimation', [
    state('color', style({'color': 'red'}))
  ])
])
class PropComp {
  @HostBinding('@myAnimation')
  String myAnimation = 'color';
}

@Component(template: '<my-comp></my-comp>', imports: [PropComp])
class PropCompParent {}

@Component(template: '<div>Some content</div>', animations: [
  trigger('myAnimation', [
    state('color', style({'color': 'red'}))
  ])
])
class ExtendsPropDir extends AnimationPropDir {}

// ----- synthetic listeners -----

@Directive(selector: '[animationListenerDir]')
class AnimationListenerDir {
  @HostBinding('@myAnimation')
  String myAnimation = 'a';
  @HostListener('@myAnimation.start')
  void onAnimationStart() => events.add('@myAnimation.start');
  @HostListener('@myAnimation.done')
  void onAnimationDone() => events.add('@myAnimation.done');
}

@Component(template: '<div animationListenerDir>Some content</div>', animations: [
  trigger('myAnimation', [
    state('a', style({'color': 'yellow'})),
    transition('* => a', [])
  ])
], imports: [
  AnimationListenerDir
])
class ListenerOnElement {}

@Component(selector: 'my-comp', template: '<div>Some content</div>', animations: [
  trigger('myAnimation', [
    state('a', style({'color': 'yellow'})),
    transition('* => a', [])
  ])
])
class ListenerComp {
  @HostBinding('@myAnimation')
  String myAnimation = 'a';
  @HostListener('@myAnimation.start')
  void onAnimationStart() => events.add('@myAnimation.start');
  @HostListener('@myAnimation.done')
  void onAnimationDone() => events.add('@myAnimation.done');
}

@Component(template: '<my-comp></my-comp>', imports: [ListenerComp])
class ListenerCompParent {}

@Component(template: '<div>Some content</div>', animations: [
  trigger('myAnimation', [
    state('a', style({'color': 'yellow'})),
    transition('* => a', [])
  ])
])
class ExtendsListenerDir extends AnimationListenerDir {}

// ----- className -----

@Component(selector: 'comp', template: '{{ className }}')
class ClassNameInput {
  @Input()
  String className = '';
}

@Component(template: '''<comp [className]="'my-className'"></comp>''', imports: [ClassNameInput])
class ClassNameApp {}

@Component(selector: 'comp', template: '{{ className }}')
class ClassInput {
  @Input('class')
  String className = '';
}

@Component(template: '''<comp class="static" [class]="'my-className'"></comp>''', imports: [ClassInput])
class ClassInputApp {}

// ----- nested change detection -----

@Component(
    selector: 'child',
    template: '<div [class.ready-child]="readyTpl()"></div>',
    host: {'[class.ready-host]': 'readyHost()'})
class ReadyChild {
  final readyTpl = signal(false);
  final readyHost = signal(false);
}

void _makeReady(ComponentRef<ReadyChild> child) {
  child.instance.readyHost.set(true);
  child.instance.readyTpl.set(true);
  child.changeDetectorRef.detectChanges();
}

@Component(selector: 'parent', template: '<div><div #template></div><p>{{ prop }}</p></div>')
class SetterParent implements AfterViewInit {
  String _prop = '';
  @ViewChild('template', read: ViewContainerRef)
  late ViewContainerRef vcr;
  ComponentRef<ReadyChild>? child;

  @Input()
  set prop(String value) {
    _prop = value;
    final child = this.child;
    if (child != null && value == 'go') _makeReady(child);
  }

  String get prop => _prop;

  @override
  void ngAfterViewInit() => child = vcr.createComponent(ReadyChildNgDef);
}

@Component(template: '<parent [prop]="prop()"></parent>', imports: [SetterParent])
class SetterApp {
  final prop = signal('a');
}

@Component(selector: 'parent', template: '<div><div #template></div></div>')
class HookParent implements DoCheck, AfterViewInit {
  @Input()
  bool updateChild = false;
  @ViewChild('template', read: ViewContainerRef)
  late ViewContainerRef vcr;
  ComponentRef<ReadyChild>? child;

  @override
  void ngDoCheck() {
    if (updateChild) _makeReady(child!);
  }

  @override
  void ngAfterViewInit() => child = vcr.createComponent(ReadyChildNgDef);
}

@Component(template: '<parent [updateChild]="updateChild()"></parent>', imports: [HookParent])
class HookApp {
  final updateChild = signal(false);
}

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(events.clear);

  SElement root(ComponentFixture<Object?> fixture) => fixture.nativeElement as SElement;
  SElement query(ComponentFixture<Object?> fixture, String selector) => root(fixture).querySelectorAll(selector).first;
  String? styleOf(SElement element) => element.getAttribute('style');

  group('with synthetic (animations) props', () {
    setUp(() =>
        TestBed.configureTestingModule(providers: [ValueProvider(PLATFORM_ID, 'browser'), provideNoopAnimations()]));

    ComponentFixture<C> create<C>(ComponentDef<C> def) => TestBed.createComponent(def)..detectChanges();

    test('should work when directive contains synthetic props', () {
      expect(styleOf(query(create(PropOnElementNgDef), 'div')), contains('color: red'));
    });

    test('should work when directive contains synthetic props and directive is applied to a component', () {
      expect(styleOf(query(create(PropOnComponentNgDef), 'my-comp')), contains('color: green'));
    });

    test('should work when component contains synthetic props', () {
      expect(styleOf(root(create(PropCompNgDef))), contains('color: red'));
    });

    test('should work when child component contains synthetic props', () {
      expect(styleOf(query(create(PropCompParentNgDef), 'my-comp')), contains('color: red'));
    });

    test('should work when component extends a directive that contains synthetic props', () {
      expect(styleOf(root(create(ExtendsPropDirNgDef))), contains('color: red'));
    });

    const fired = ['@myAnimation.start', '@myAnimation.done'];

    test('should work when directive contains synthetic listeners', () async {
      final fixture = create(ListenerOnElementNgDef);
      await fixture.whenStable();
      expect(styleOf(query(fixture, 'div')), contains('color: yellow'));
      expect(events, fired);
    });

    test('should work when component contains synthetic listeners', () async {
      final fixture = create(ListenerCompNgDef);
      await fixture.whenStable();
      expect(styleOf(root(fixture)), contains('color: yellow'));
      expect(events, fired);
    });

    test('should work when child component contains synthetic listeners', () async {
      final fixture = create(ListenerCompParentNgDef);
      await fixture.whenStable();
      expect(styleOf(query(fixture, 'my-comp')), contains('color: yellow'));
      expect(events, fired);
    });

    test('should work when component extends a directive that contains synthetic listeners', () async {
      final fixture = create(ExtendsListenerDirNgDef);
      await fixture.whenStable();
      expect(styleOf(root(fixture)), contains('color: yellow'));
      expect(events, fired);
    });
  });

  test('should write to a `className` input binding', () {
    final fixture = TestBed.createComponent(ClassNameAppNgDef)..detectChanges();
    expect(query(fixture, 'comp').textContent, 'my-className');
  });

  test('should write combined class attribute and class binding to the class input', () {
    final fixture = TestBed.createComponent(ClassInputAppNgDef)..detectChanges();
    expect(query(fixture, 'comp').textContent, 'static my-className');
  });

  test('should allow detectChanges to be run in a property change that causes additional styling to be rendered', () {
    final fixture = TestBed.createComponent(SetterAppNgDef)..detectChanges(false);
    expect(root(fixture).querySelectorAll('.ready-host'), isEmpty);
    expect(root(fixture).querySelectorAll('.ready-child'), isEmpty);
    fixture.componentInstance.prop.set('go');
    fixture.detectChanges(false);
    expect(root(fixture).querySelectorAll('.ready-host'), hasLength(1));
    expect(root(fixture).querySelectorAll('.ready-child'), hasLength(1));
  });

  test('should allow detectChanges to be run in a hook that causes additional styling to be rendered', () {
    final fixture = TestBed.createComponent(HookAppNgDef)..detectChanges(false);
    expect(root(fixture).querySelectorAll('.ready-host'), isEmpty);
    expect(root(fixture).querySelectorAll('.ready-child'), isEmpty);
    fixture.componentInstance.updateChild.set(true);
    fixture.detectChanges(false);
    expect(root(fixture).querySelectorAll('.ready-host'), hasLength(1));
    expect(root(fixture).querySelectorAll('.ready-child'), hasLength(1));
  });
}
