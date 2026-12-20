// The browser parts of ngtest 5.0.0-dev.3's tests (ngx_test 9.0.0-dev.2,
// package:web): components created in a given host element
// (`test/bootstrap_test.dart`, `test/frontend/bed_lifecycle_test.dart`,
// `test/frontend/compatibility_test.dart`), and the `package:web` types of
// the ngx_test entry point (`rootElement`, native events).
// Copyright 2016, the Dart project authors. BSD license: see
// lib/src/compat/testing/LICENSE.
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:ngx_next/compat/ngx_dart/angular.dart';
import 'package:ngx_next/compat/ngx_test/compatibility.dart';
import 'package:ngx_next/compat/ngx_test/ngx_test.dart';
import 'package:ngx_next/src/compat/testing/bootstrap.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'web_test.template.dart' as ng;

Injector noopInjector(Injector i) => i;

void main() {
  late Element docRoot;
  late Element testRoot;

  setUp(() {
    docRoot = document.createElement('doc-root');
    testRoot = document.createElement('ng-test-bed-example-test');
    docRoot.append(testRoot);
  });

  tearDown(disposeAnyRunningTest);

  group('bootstrapForTest', () {
    test('should create a new component in the DOM', () async {
      final host = HTMLDivElement();
      final test = await bootstrapForTest<HelloWorld>(ng.HelloWorldNgFactory, host, noopInjector);
      expect(host.textContent, contains('Hello World'));
      test.destroy();
    });

    test('should call an asynchronous handler before initial load', () async {
      final host = HTMLDivElement();
      final test = await bootstrapForTest<BeforeChangeDetection>(
        ng.BeforeChangeDetectionNgFactory,
        host,
        noopInjector,
        beforeChangeDetection: (comp) async => comp.users.add('Mati'),
      );
      expect(host.textContent, contains('Hello Mati!'));
      test.destroy();
    });
  });

  test('should render, update, and destroy a component', () async {
    // We are going to verify that the document root has a new node created (our
    // component), the node is updated (after change detection), and after
    // destroying the test the document root has been cleared.
    final testBed = NgTestBed<AngularLifecycle>(
      ng.AngularLifecycleNgFactory,
      host: testRoot,
    );
    final NgTestFixture<AngularLifecycle> fixture = await testBed.create();
    expect(docRoot.textContent, isEmpty);
    await fixture.update((c) => c.value = 'New value');
    expect(docRoot.textContent, equals('New value'));
    await fixture.dispose();
    expect(docRoot.textContent, isEmpty);
  });

  group('with injector', () {
    late NgTestBed<AngularInjector> testBed;
    TestService? testService;

    setUp(() {
      testService = null;
      testBed = NgTestBed(
        ng.AngularInjectorNgFactory,
        host: testRoot,
        rootInjector: (i) => Injector.map({TestService: TestService()}, i),
      );
    });

    test('should render, update, and destroy a component', () async {
      final fixture = await testBed.create();
      expect(docRoot.textContent, isEmpty);
      testService = injectFromFixture(fixture, TestService);
      await fixture.update((_) => testService!.value = 'New value');
      expect(docRoot.textContent, 'New value');
      await fixture.dispose();
      expect(docRoot.textContent, isEmpty);
    });

    test('should handle asynchronous beforeComponentCreated', () async {
      final fixture = await testBed.create(beforeComponentCreated: (i) async {
        await Future<void>.delayed(Duration(milliseconds: 20));
        testService = i.provideType(TestService);
        testService!.value = 'New value';
      });
      expect(docRoot.textContent, 'New value');
      await fixture.dispose();
    });
  });

  group('package:web types', () {
    test('rootElement is an Element of the page, in <ng-test-bed>', () async {
      final fixture = await NgTestBed<HelloWorld>(ng.HelloWorldNgFactory).create();
      final Element root = fixture.rootElement;
      expect(root.tagName.toLowerCase(), 'hello-world');
      expect(root.parentElement!.tagName.toLowerCase(), 'ng-test-bed');
      expect(root.parentElement!.parentElement, document.body);
      expect((root.innerHTML as JSString).toDart, 'Hello World');
      await fixture.dispose();
      expect(document.querySelector('ng-test-bed'), isNull);
    });

    test('native events update the component', () async {
      final fixture = await NgTestBed<Counter>(ng.CounterNgFactory).create();
      expect(fixture.text, '0');
      await fixture.update((_) {
        (fixture.rootElement.querySelector('button') as HTMLButtonElement).click();
      });
      expect(fixture.text, '1');
      expect(fixture.assertOnlyInstance.events.single, isA<MouseEvent>());
    });

    test('errors of native event handlers fail update', () async {
      final fixture = await NgTestBed<Counter>(ng.CounterNgFactory).create();
      expect(
        fixture.update((c) {
          c.throwOnClick = true;
          (fixture.rootElement.querySelector('button') as HTMLButtonElement).click();
        }),
        throwsA(isStateError),
      );
    });

    test('element references are typed as their package:web classes', () async {
      final fixture = await NgTestBed<TypedRefs>(ng.TypedRefsNgFactory).create();
      final c = fixture.assertOnlyInstance;
      expect(c.input, isA<HTMLInputElement>());
      expect(c.custom, isA<HTMLElement>());
      await fixture.update((_) {
        final box = fixture.rootElement.querySelector('input') as HTMLInputElement;
        box.checked = true;
        box.dispatchEvent(Event('change'));
      });
      expect(c.checked, isTrue);
      expect(fixture.text, contains('section'));
    });

    test('gives elements to the content queries of elements', () async {
      final fixture = await NgTestBed<ElementQueries>(ng.ElementQueriesNgFactory).create();
      final queries = fixture.assertOnlyInstance.queries!;
      expect([for (final e in queries.all!) e.tagName], ['DIV', 'B']);
      expect(queries.first!.tagName, 'DIV');
    });

    test('reads the members of events', () async {
      final fixture = await NgTestBed<EventMembers>(ng.EventMembersNgFactory).create();
      final box = fixture.rootElement.querySelector('input')!;
      final link = fixture.rootElement.querySelector('a')!;
      await fixture.update((_) {
        box.dispatchEvent(KeyboardEvent('keydown', KeyboardEventInit(key: 'a', ctrlKey: true)));
        box.dispatchEvent(KeyboardEvent('keyup', KeyboardEventInit(key: 'Enter')));
      });
      final click = MouseEvent('click', MouseEventInit(bubbles: true, cancelable: true, clientX: 7));
      await fixture.update((_) => link.dispatchEvent(click));
      expect(click.defaultPrevented, isTrue);
      expect(fixture.assertOnlyInstance.log, ['a true', 'keyup Enter', 'host 7', 'A']);
    });

    test('setHost and fork keep the package:web types', () async {
      final bed = NgTestBed<HelloWorld>(ng.HelloWorldNgFactory).setHost(testRoot).fork();
      final fixture = await bed.create();
      expect(fixture.rootElement.parentElement, testRoot);
      expect(docRoot.textContent, 'Hello World');
    });
  });
}

@Component(selector: 'hello-world', template: 'Hello World')
class HelloWorld {}

@Component(selector: 'test', template: 'Hello {{users.first}}!')
class BeforeChangeDetection {
  final users = <String>[];
}

@Component(selector: 'test', template: '{{value}}')
class AngularLifecycle {
  String value = '';
}

@Component(selector: 'test', template: '{{value}}')
class AngularInjector {
  final TestService _testService;

  AngularInjector(this._testService);

  String? get value => _testService.value;
}

@Injectable()
class TestService {
  String? value;
}

@Component(selector: 'counter', template: '<button (click)="onClick">{{count}}</button>')
class Counter {
  var count = 0;
  var throwOnClick = false;
  final events = <Object>[];

  void onClick(MouseEvent event) {
    if (throwOnClick) throw StateError('click');
    events.add(event);
    count++;
  }
}

@Component(
  selector: 'event-members',
  template: r'''
    <input (keydown)="add($event.key); ctrl = $event.ctrlKey" (keyup.enter)="add($event.type + ' ' + $event.key)">
    <a href="#" mark (click)="$event.preventDefault(); tag($event)">a</a>
  ''',
  directives: [MarkDirective],
  visibility: Visibility.all,
)
class EventMembers {
  final log = <String>[];
  set ctrl(bool value) => log.last += ' $value';
  void add(String text) => log.add(text);
  void tag(MouseEvent event) => log.add((event.target as Element).tagName);
}

@Directive(selector: '[mark]')
class MarkDirective {
  MarkDirective(this._comp);
  final EventMembers _comp;

  @HostListener('click', [r'$event.clientX'])
  void onClick(num x) => _comp.add('host $x');
}

@Component(
  selector: 'typed-refs',
  template: '''
    <input #box type="checkbox" (change)="checked = box.checked">
    <section #custom>{{ custom.tagName.toLowerCase() }}</section>
    <span>{{ remember(box, custom) }}</span>
  ''',
)
class TypedRefs {
  bool checked = false;
  HTMLInputElement? input;
  Element? custom;

  String remember(HTMLInputElement input, Element custom) {
    this.input = input;
    this.custom = custom;
    return '';
  }
}

@Directive(selector: '[element-queries]')
class ContentElements {
  @ContentChildren('own,child')
  List<HTMLElement>? all;

  @ContentChild('own')
  HTMLElement? first;
}

@Component(
  selector: 'test',
  template: '<div element-queries #own><b #child></b></div>',
  directives: [ContentElements],
)
class ElementQueries {
  @ViewChild(ContentElements)
  ContentElements? queries;
}
