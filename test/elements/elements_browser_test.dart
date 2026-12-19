// Port of angular/packages/elements/test/{component-factory-strategy,
// create-custom-element,create-custom-element-env,extract-projectable-nodes,
// slots,utils}_spec.ts.
//
// The specs about an `events` that is missing before `connect()` and about
// elements whose constructor did not run (polyfills) do not apply: `events`
// is not nullable, and the state of an element does not depend on the
// constructor.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/browser.dart' as browser;
import 'package:ngx_next/core.dart';
import 'package:ngx_next/elements.dart';
import 'package:ngx_next/src/elements/utils.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'components.ngx.dart';

web.HTMLElement _div() => web.document.createElement('div') as web.HTMLElement;

void _callback(web.HTMLElement element, String name) => (element as JSObject).callMethod<JSAny?>(name.toJS);

class _TestStrategy implements NgElementStrategy {
  web.HTMLElement? connectedElement;
  bool disconnectCalled = false;
  final Map<String, Object?> inputs = {};
  final StreamController<NgElementStrategyEvent> controller = StreamController.broadcast(sync: true);

  @override
  Stream<NgElementStrategyEvent> get events => controller.stream;

  @override
  void connect(web.HTMLElement element) {
    controller.add(const NgElementStrategyEvent('strategy-event', 'connect'));
    connectedElement = element;
  }

  @override
  void disconnect() => disconnectCalled = true;

  @override
  Object? getInputValue(String property) => inputs[property];

  @override
  void setInputValue(String property, Object? value, [Object? Function(Object? value)? transform]) =>
      inputs[property] = transform == null ? value : transform(value);
}

class _TestStrategyFactory implements NgElementStrategyFactory {
  _TestStrategyFactory(this.strategy);
  final _TestStrategy strategy;

  @override
  NgElementStrategy create(Injector injector) => strategy;
}

void main() {
  group('ComponentNgElementStrategy', () {
    late ComponentNgElementStrategy strategy;
    late ApplicationRef app;

    registerTestBedHooks(setUp, tearDown);
    setUp(() {
      TestBed.configureTestingModule(providers: [provideZoneChangeDetection()]);
      app = TestBed.inject<ApplicationRef>(ApplicationRef);
      strategy = const ComponentNgElementStrategyFactory(StrategyCmpNgDef)
          .create(TestBed.inject<Injector>(Injector)) as ComponentNgElementStrategy;
    });

    StrategyCmp component() => strategy.componentRef!.instance as StrategyCmp;
    List<(String, Object?)> record() {
      final events = <(String, Object?)>[];
      strategy.events.listen((e) => events.add((e.name, e.value)));
      return events;
    }

    List<(String, Object?, Object?, bool)> changes(Map<String, SimpleChange> changes) =>
        [for (final c in changes.entries) (c.key, c.value.previousValue, c.value.currentValue, c.value.firstChange)];

    test('gives the events emitted once connected', () {
      final events = record();
      strategy.connect(_div());
      expect(events, isEmpty);
      component().output1.emit('1a');
      component().output1.emit('1b');
      component().output3.emit('3a');
      expect(events, [('templateOutput1', '1a'), ('templateOutput1', '1b'), ('templateOutput3', '3a')]);
    });

    group('after connected', () {
      setUp(() {
        strategy
          ..setInputValue('fooFoo', 'fooFoo-1')
          ..setInputValue('falsyNull', null)
          ..setInputValue('falsyEmpty', '')
          ..setInputValue('falsyFalse', false)
          ..setInputValue('falsyZero', 0)
          ..connect(_div());
      });

      test('detects changes', () => expect(component().cdCalls, 2));

      test('initializes the component with the values', () {
        expect(strategy.getInputValue('fooFoo'), 'fooFoo-1');
        expect(component().fooFoo, 'fooFoo-1');
        expect(component().falsyEmpty, '');
        expect(strategy.getInputValue('falsyFalse'), isFalse);
        expect(component().falsyZero, 0);
      });

      test('calls ngOnChanges with the changes', () {
        expect(changes(component().simpleChanges.first), unorderedEquals([
          ('fooFoo', null, 'fooFoo-1', true),
          ('falsyNull', null, null, true),
          ('falsyEmpty', null, '', true),
          ('falsyFalse', null, false, true),
          ('falsyZero', null, 0, true),
        ]));
      });
    });

    test('caches the values set before it is connected', () {
      strategy.setInputValue('fooFoo', 'fooFoo-1');
      expect(strategy.getInputValue('fooFoo'), 'fooFoo-1');
      expect(strategy.componentRef, isNull);
    });

    group('when inputs change and connected', () {
      setUp(() async {
        strategy.connect(_div());
        await app.whenStable();
        expect(component().cdCalls, 2);
        component().cdCalls = 0;
      });

      test('sets the input of the component and detects changes', () async {
        strategy.setInputValue('fooFoo', 'fooFoo-1');
        expect(component().fooFoo, 'fooFoo-1');
        await app.whenStable();
        expect(component().cdCalls, 1);
        // Read in the zone, as Angular does: it detects changes again.
        expect(strategy.getInputValue('fooFoo'), 'fooFoo-1');
        expect(changes(component().simpleChanges.first), [('fooFoo', null, 'fooFoo-1', true)]);
      });

      test('maps the property to the public name', () {
        strategy.setInputValue('barBar', 'barBar-1');
        expect(component().barBar, 'barBar-1');
        expect(strategy.getInputValue('barBar'), 'barBar-1');
      });

      test('detects changes even when updated during change detection', () async {
        onDriverChecked = () {
          NgZone.assertInAngularZone();
          strategy.setInputValue('fooFoo', 'fooFoo-2');
        };
        addTearDown(() => onDriverChecked = () {});
        final driver = createComponent(DriverCmpNgDef, environmentInjector: app.injector);
        app.attachView(driver.rootView!);
        await app.whenStable();
        expect(component().fooFoo, 'fooFoo-2');
        expect(component().cdCalls, 2);
      });
    });

    test('can be disconnected before it is connected', () {
      strategy.disconnect();
      expect(strategy.componentRef, isNull);
    });

    test('destroys the component after the destroy delay', () async {
      strategy.connect(_div());
      var destroyed = false;
      strategy.componentRef!.onDestroy(() => destroyed = true);
      strategy.disconnect();
      expect(destroyed, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(destroyed, isTrue);
    });

    test('keeps the component when the element is moved', () async {
      final element = _div();
      strategy.connect(element);
      final ref = strategy.componentRef;
      strategy.disconnect();
      strategy.connect(element);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(strategy.componentRef, same(ref));
    });
  });

  group('createCustomElement', () {
    var selectorUid = 0;
    late web.HTMLElement container;
    late ApplicationRef app;
    late _TestStrategy strategy;

    setUp(() async {
      container = _div();
      web.document.body!.appendChild(container);
      app = await browser.createApplication();
      strategy = _TestStrategy();
    });
    tearDown(() {
      app.destroy();
      container.remove();
    });

    (String, NgElementConstructor) define(ComponentDef<Object?> def,
        {bool register = true, bool defaultStrategy = false}) {
      final name = 'test-element-${++selectorUid}';
      final constructor = createCustomElement(def,
          injector: app.injector, strategyFactory: defaultStrategy ? null : _TestStrategyFactory(strategy));
      if (register) defineCustomElement(name, constructor);
      return (name, constructor);
    }

    String? string(web.HTMLElement e, String property) => ((e as JSObject)[property] as JSString?)?.toDart;

    test('observes the attributes of the inputs', () {
      final (_, constructor) = define(TestCmpNgDef);
      expect([for (final a in constructor.observedAttributes.toDart) a.toDart],
          unorderedEquals(['foo-foo', 'barbar', 'foo-transformed', 'foo-signal']));
    });

    test('sends input values from attributes when connected', () {
      final (_, constructor) = define(TestCmpNgDef);
      final element = constructor.create(app.injector)
        ..setAttribute('foo-foo', 'value-foo-foo')
        ..setAttribute('barbar', 'value-barbar')
        ..setAttribute('foo-transformed', 'truthy')
        ..setAttribute('foo-signal', 'value-signal');
      _callback(element, 'connectedCallback');
      expect(strategy.connectedElement == element, isTrue);
      expect(strategy.inputs, {
        'fooFoo': 'value-foo-foo',
        'barBar': 'value-barbar',
        'fooTransformed': true,
        'fooSignal': 'value-signal',
      });
    });

    test('listens to output events while connected', () {
      final (_, constructor) = define(TestCmpNgDef);
      final element = constructor.create();
      final events = <String>[];
      void listener(web.CustomEvent e) => events.add((e.detail as JSString).toDart);
      element.addEventListener('some-event', listener.toJS);
      element.addEventListener('strategy-event', listener.toJS);
      _callback(element, 'connectedCallback');
      // Including those of the initialization.
      expect(events, ['connect']);
      strategy.controller.add(const NgElementStrategyEvent('some-event', 'event-value'));
      expect(events, ['connect', 'event-value']);
      _callback(element, 'disconnectedCallback');
      expect(strategy.disconnectCalled, isTrue);
      strategy.controller.add(const NgElementStrategyEvent('some-event', 'event-value'));
      expect(events, hasLength(2));
    });

    test('has getters and setters of the inputs', () {
      final (_, constructor) = define(TestCmpNgDef);
      final element = constructor.create() as JSObject;
      element['fooFoo'] = 'foo'.toJS;
      element['barBar'] = 'bar'.toJS;
      element['fooTransformed'] = 'truthy'.toJS;
      expect(strategy.inputs, {'fooFoo': 'foo', 'barBar': 'bar', 'fooTransformed': true});
      expect((element['fooTransformed'] as JSBoolean).toDart, isTrue);
    });

    test('captures properties set before upgrading the element', () {
      final (name, constructor) = define(TestCmpNgDef, register: false);
      final element = web.document.createElement(name) as web.HTMLElement;
      (element as JSObject)
        ..['fooFoo'] = 'foo-prop'.toJS
        ..['barBar'] = 'bar-prop'.toJS
        ..['fooTransformed'] = 'truthy'.toJS;
      expect(string(element, 'fooFoo'), 'foo-prop');

      defineCustomElement(name, constructor);
      web.window.customElements.upgrade(element);
      element.setAttribute('barbar', 'bar-attr');
      expect(string(element, 'barBar'), 'bar-attr');
      (element as JSObject)['fooFoo'] = 'foo-prop-2'.toJS;
      container.appendChild(element);
      expect(strategy.inputs, {'fooFoo': 'foo-prop-2', 'barBar': 'bar-attr', 'fooTransformed': true});
    });

    test('gives the values of the component', () {
      final (name, constructor) = define(TestCmpNgDef, register: false, defaultStrategy: true);
      final element = web.document.createElement(name) as web.HTMLElement
        ..setAttribute('foo-signal', 'value-signal')
        ..setAttribute('foo-transformed', 'x');
      defineCustomElement(name, constructor);
      container.appendChild(element);
      expect(string(element, 'fooSignal'), 'value-signal');
      // The initial value of an input which was not set.
      expect(string(element, 'fooFoo'), 'foo');
      expect(((element as JSObject)['fooTransformed'] as JSBoolean).toDart, isTrue);
      expect(element.textContent, 'TestComponent|foo(foo)|bar()');
      element.remove();
    });

    test('does not unpack the signal value of a decorator input', () {
      final (name, _) = define(SignalCmpNgDef, defaultStrategy: true);
      final element = web.document.createElement(name) as web.HTMLElement;
      container.appendChild(element);
      final value = (element as JSObject)['fooFoo'] as JSBoxedDartObject;
      expect(isSignal(value.toDart), isTrue);
    });

    test('gives the value of a model written by the component', () {
      final (name, _) = define(SignalCmpNgDef, defaultStrategy: true);
      final element = web.document.createElement(name) as web.HTMLElement;
      container.appendChild(element);
      (element as JSObject)['count'] = 3.toJS;
      expect((element['count'] as JSNumber).toDartInt, 3);
    });

    test('uses the injector of the application', () {
      final (name, _) = define(HelloCmpNgDef, defaultStrategy: true);
      container.appendChild(web.document.createElement(name));
      expect(container.textContent, 'Hello, standalone element!');
    });

    test('projects the child nodes of the element', () {
      final (name, _) = define(ProjectingCmpNgDef, defaultStrategy: true);
      container.innerHTML = '<$name>text<u first=""></u><s></s></$name>'.toJS;
      expect((container.firstElementChild!.innerHTML as JSString).toDart.replaceAll(RegExp(' _ng[^ >]*'), ''),
          '<b><u first=""></u></b><i>text<s></s></i>');
    });

    group('slots', () {
      web.Element connect(ComponentDef<Object?> def, String content) {
        final (name, _) = define(def, defaultStrategy: true);
        container.innerHTML = '<$name>$content</$name>'.toJS;
        return container.querySelector(name)!;
      }

      test('project the content', () {
        final element = connect(DefaultSlotCmpNgDef, '<span class="projected"></span>');
        final slot = element.shadowRoot!.querySelector('slot') as web.HTMLSlotElement;
        expect(slot.assignedNodes().toDart.first == container.querySelector('span.projected'), isTrue);
      });

      test('are matched by name', () {
        final element = connect(NamedSlotsCmpNgDef, '<span id="h" slot="header"></span><span id="b" slot="body"></span>');
        for (final (id, name) in [('h', 'header'), ('b', 'body')]) {
          expect(
              container.querySelector('#$id')!.assignedSlot == element.shadowRoot!.querySelector('slot[name=$name]'),
              isTrue);
        }
      });

      test('emit slotchange events', () async {
        final (name, _) = define(SlotEventsCmpNgDef, defaultStrategy: true);
        final element = web.document.createElement(name) as web.HTMLElement;
        element.appendChild(web.document.createElement('span'));
        final changed = Completer<void>();
        element.addEventListener('slotEventsChange', ((web.Event _) => changed.complete()).toJS);
        container.appendChild(element);
        int count() => ((element as JSObject)['slotEvents'] as JSArray<JSAny?>).length;
        expect(count(), 0);
        await changed.future;
        expect(count(), 1);
      });
    });
  });

  group('extractProjectableNodes', () {
    late web.HTMLElement element;
    late List<web.Node> childNodes;

    setUp(() {
      element = _div()
        ..innerHTML = ('<div class="foo" first=""><span class="bar"></span></div><span id="bar"></span><!-- Comment -->'
                'Text<blink class="foo" id="quux"></blink>More text')
            .toJS;
      childNodes = [for (var i = 0; i < element.childNodes.length; i++) element.childNodes.item(i)!];
    });

    final cases = <String, Map<String, List<int>>>{
      'matches each node to the corresponding selector': {
        '[first]': [0],
        '#bar': [1],
        '#quux': [4],
      },
      'ignores non-matching nodes': {'.zoo': []},
      'only matches top-level child nodes': {
        'span': [1],
        '.bar': [],
      },
      'supports complex selectors': {
        '.foo:not(div)': [4],
        'div + #bar': [1],
      },
      'matches each node with the first matching selector': {
        'div': [0],
        '.foo': [4],
        'blink': [],
      },
      'matches non-element nodes to *': {
        'div,span,blink': [0, 1, 4],
        '*': [2, 3, 5],
      },
      'matches otherwise unmatched nodes to *': {
        'div,blink': [0, 4],
        '*': [1, 2, 3, 5],
      },
      'gives lower priority to * (even if it appears first)': {
        '*': [2, 3, 5],
        'div,span,blink': [0, 1, 4],
      },
    };
    cases.forEach((name, expected) {
      test(name, () {
        final actual = extractProjectableNodes(element, expected.keys.toList());
        expect([
          for (final nodes in actual) [for (final n in nodes) childNodes.indexWhere((c) => c == n)]
        ], expected.values.toList());
      });
    });
  });

  test('camelToDashCase', () {
    expect(camelToDashCase('fooBarBazQux'), 'foo-bar-baz-qux');
    expect(camelToDashCase('foo1Bar2Baz3Qux4'), 'foo1-bar2-baz3-qux4');
    expect(camelToDashCase('fooBar-baz-Qux'), 'foo-bar-baz--qux');
  });
}
