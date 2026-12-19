// Port of angular/packages/core/test/acceptance/create_component_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

void main() {
  registerTestBedHooks(setUp, tearDown);
  setUp(logs.clear);

  late EnvironmentInjector environmentInjector;
  late Renderer renderer;
  setUp(() {
    environmentInjector = TestBed.inject<EnvironmentInjector>(EnvironmentInjector);
    renderer = TestBed.inject<Renderer>(Renderer);
  });

  ComponentRef<RootComp> create({List<Object> directives = const [], List<Binding> bindings = const []}) =>
      createComponent(RootCompNgDef,
          environmentInjector: environmentInjector, directives: directives, bindings: bindings);

  Matcher throwsMessage(String message) => throwsA(predicate((e) => '$e'.contains(message), message));

  test('creates a host element matching the selector', () {
    final ref = create()..changeDetectorRef.detectChanges();
    final host = DebugElement(ref.location.nativeElement);
    expect(host.name.toLowerCase(), 'root-comp');
    expect(host.attributes['data-kind'], 'root');
    expect(host.classes.keys, contains('some-class'));
  });

  test('projects nodes and injects from the element, then the environment injector', () {
    final hostElement = renderer.createElement('div');
    final ref = createComponent(ProjectingCompNgDef,
        environmentInjector: environmentInjector,
        hostElement: hostElement,
        elementInjector: Injector.create(providers: [const ValueProvider(token, 'element')]),
        projectableNodes: [
          [renderer.createText('1')],
          [renderer.createText('2')]
        ])
      ..changeDetectorRef.detectChanges();
    expect(ref.location.nativeElement, same(hostElement));
    expect(textContentOf(hostElement), '1|2');
    expect(ref.instance.tokenValue, 'element');
  });

  group('directives', () {
    test('are created after the component and destroyed with it', () {
      final ref = create(directives: [AttachedDirNgDef]);
      final dir = ref.injector.get<AttachedDir>(AttachedDir);
      expect(ref.injector.get<RootHostDir>(RootHostDir), isNotNull);
      ref.setInput('attachedValue', 5);
      expect(ref.injector.get<RootHostDir>(RootHostDir).value, 5);
      ref.setInput('value', 6);
      expect((ref.instance.value(), dir.value), (6, 6));
      ref.destroy();
      expect(logs.last, 'AttachedDir destroyed');
    });

    test('cannot be applied twice', () {
      expect(() => create(directives: [AttachedDirNgDef, AttachedDirNgDef]), throwsMessage('NG0309'));
    });

    test('must be directive definitions', () {
      expect(() => create(directives: [AttachedDir]), throwsMessage('NG0916'));
    });
  });

  group('input bindings', () {
    test('bind the component and its host directives only', () {
      final value = signal<Object?>('a');
      final ref = create(
        directives: [AttachedDirNgDef],
        bindings: [inputBinding('value', value.call), inputBinding('aliased', () => 'x')],
      )..changeDetectorRef.detectChanges();
      expect(textContentOf(ref.location.nativeElement), 'a||');
      expect(ref.injector.get<AttachedDir>(AttachedDir).value, isNull);
      expect(ref.injector.get<RootInputDir>(RootInputDir).value, 'x');
      value.set('b');
      ref.changeDetectorRef.detectChanges();
      expect(textContentOf(ref.location.nativeElement), 'b||');
    });

    test('bind a directive and its host directives, calling ngOnChanges', () {
      final value = signal(1);
      final ref = create(directives: [
        DirectiveWithBindings(
            AttachedDirNgDef, [inputBinding('value', value.call), inputBinding('attachedValue', value.call)])
      ])
        ..changeDetectorRef.detectChanges();
      final hostDir = ref.injector.get<RootHostDir>(RootHostDir);
      expect((ref.injector.get<AttachedDir>(AttachedDir).value, hostDir.value), (1, 1));
      value.set(2);
      ref.changeDetectorRef.detectChanges();
      ref.changeDetectorRef.detectChanges();
      expect([for (final c in hostDir.changes) (c.previousValue, c.currentValue, c.firstChange)],
          [(null, 1, true), (1, 2, false)]);
    });

    test('updates when attached to the application', () async {
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final value = signal('a');
      final ref = create(bindings: [inputBinding('plain', value.call)]);
      app.attachView(ref.rootView!);
      await app.whenStable();
      expect(textContentOf(ref.location.nativeElement), '|a|');
      value.set('b');
      await app.whenStable();
      expect(textContentOf(ref.location.nativeElement), '|b|');
    });

    test('report unknown inputs, and setInput cannot be used with them', () {
      expect(() => create(bindings: [inputBinding('nope', () => 1)]), throwsMessage('NG0315'));
      final ref = create(bindings: [inputBinding('value', () => 1)]);
      expect(() => ref.setInput('value', 2), throwsMessage('NG0317'));
    });
  });

  group('output bindings', () {
    test('listen to the component until it is destroyed', () {
      final events = <int>[];
      final ref = create(bindings: [outputBinding<int>('event', events.add)]);
      ref.instance.event.emit(1);
      ref.destroy();
      expect(events, [1]);
    });

    test('listen to a directive and its host directives', () {
      final events = <Object?>[];
      final ref = create(directives: [
        DirectiveWithBindings(AttachedDirNgDef, [outputBinding<Object?>('changed', events.add)])
      ]);
      ref.injector.get<RootHostDir>(RootHostDir).changed.emit('host');
      ref.injector.get<AttachedDir>(AttachedDir).changed.emit('dir');
      expect(events, ['host', 'dir']);
    });

    test('report unknown outputs', () {
      expect(() => create(bindings: [outputBinding<int>('nope', (_) {})]), throwsMessage('NG0316'));
    });
  });

  test('two-way bindings', () {
    final value = signal('initial');
    final ref = create(bindings: [twoWayBinding('two', value)])..changeDetectorRef.detectChanges();
    expect(ref.instance.two(), 'initial');
    value.set('outside');
    ref.changeDetectorRef.detectChanges();
    expect(ref.instance.two(), 'outside');
    ref.instance.two.set('inside');
    expect(value(), 'inside');
  });

  test('ViewContainerRef.createComponent and TestBed.createComponent take bindings', () {
    final value = signal('a');
    final fixture = TestBed.createComponent(VcrHostNgDef);
    final ref = fixture.componentInstance.vcr
        .createComponent(RootCompNgDef, directives: [AttachedDirNgDef], bindings: [inputBinding('value', value.call)]);
    fixture.detectChanges();
    expect(textContentOf(ref.location.nativeElement), 'a||');
    value.set('b');
    fixture.detectChanges();
    expect(textContentOf(ref.location.nativeElement), 'b||');

    final bound = TestBed.createComponent(RootCompNgDef, bindings: [inputBinding('plain', () => 1)])..detectChanges();
    expect(bound.componentInstance.plain, 1);
  });
}
