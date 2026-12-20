// The `@defer` triggers of the browser: port of the cases of
// angular/packages/core/test/acceptance/defer_spec.ts about event listeners
// and intersection observers.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/src/core/defer/idle_service.dart';
import 'package:ngx_next/src/core/defer/triggers.dart';
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/platform/browser/dom_renderer.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

/// Replaces the `IntersectionObserver` of the page.
class MockObservers {
  final List<MockObserver> active = [];
  final JSAny? _native = globalContext['IntersectionObserver'];

  void install() => globalContext['IntersectionObserver'] = ((JSFunction callback, [JSObject? options]) {
        final observer = MockObserver(callback, options);
        active.add(observer);
        return observer.asJs;
      }).toJS;

  void uninstall() => globalContext['IntersectionObserver'] = _native;

  void intersect(web.Element element, {bool isIntersecting = true}) {
    for (final observer in List.of(active)) {
      if (!observer.observed.contains(element)) continue;
      final entry = JSObject()
        ..['target'] = element
        ..['isIntersecting'] = isIntersecting.toJS;
      observer.callback.callAsFunction(null, [entry].toJS, observer.asJs);
    }
  }
}

class MockObserver {
  MockObserver(this.callback, this.options) {
    asJs['observe'] = ((web.Element e) {
      observed.add(e);
    }).toJS;
    asJs['unobserve'] = ((web.Element e) {
      observed.remove(e);
    }).toJS;
    asJs['disconnect'] = (() {
      disconnected = true;
      observed.clear();
    }).toJS;
  }
  final JSFunction callback;
  final JSObject? options;
  final JSObject asJs = JSObject();
  final List<web.Element> observed = [];
  bool disconnected = false;
}

void main() {
  final triggers = DeferTriggers.platform();
  final Renderer renderer = DomRenderer();
  late web.HTMLElement trigger;
  setUp(() => web.document.body!.append(trigger = web.document.createElement('button') as web.HTMLElement));
  tearDown(() => trigger.remove());

  for (final (name, events, register) in [
    ('hover', ['mouseenter', 'mouseover', 'focusin'], triggers.onHover),
    ('interaction', ['click', 'keydown'], triggers.onInteraction),
  ]) {
    group('on $name', () {
      test('runs for each of its events, also when their propagation stops in a child', () {
        final child = web.document.createElement('i') as web.HTMLElement;
        trigger.append(child);
        child.addEventListener(events.last, ((web.Event e) => e.stopPropagation()).toJS);
        var calls = 0;
        final remove = register(trigger, () => calls++, renderer);
        for (final event in events) {
          trigger.dispatchEvent(web.Event(event));
        }
        expect(calls, events.length);
        child.dispatchEvent(web.Event(events.last, web.EventInit(bubbles: true)));
        expect(calls, events.length + 1);
        remove();
        trigger.dispatchEvent(web.Event(events.first));
        expect(calls, events.length + 1);
      });

      test('the triggers of an element share its listeners', () {
        final added = <String>[], removed = <String>[];
        final element = trigger as JSObject;
        for (final (method, log) in [('addEventListener', added), ('removeEventListener', removed)]) {
          final native = element[method]! as JSFunction;
          element[method] = ((JSString type, JSAny listener, JSAny options) {
            log.add(type.toDart);
            native.callAsFunction(element, type, listener, options);
          }).toJS;
        }
        final log = <int>[];
        final removers = [for (var i = 0; i < 2; i++) register(trigger, () => log.add(i), renderer)];
        expect(added, events);
        trigger.dispatchEvent(web.Event(events.first));
        expect(log, [0, 1]);
        removers[0]();
        expect(removed, isEmpty);
        removers[1]();
        expect(removed, events);
      });
    });
  }

  group('on viewport', () {
    late MockObservers observers;
    setUp(() => observers = MockObservers()..install());
    tearDown(() => observers.uninstall());

    test('runs when the trigger intersects the viewport', () {
      var calls = 0;
      final remove = triggers.onViewport(trigger, () => calls++, null);
      observers.intersect(trigger, isIntersecting: false);
      expect(calls, 0);
      observers.intersect(trigger);
      expect(calls, 1);
      remove();
      expect(observers.active.single.disconnected, isTrue);
    });

    test('shares an observer, disconnected with its last trigger', () {
      final other = web.document.createElement('button');
      final log = <String>[];
      final removers = [
        triggers.onViewport(trigger, () => log.add('1'), null),
        triggers.onViewport(trigger, () => log.add('2'), null),
        triggers.onViewport(other, () => log.add('3'), null),
      ];
      final observer = observers.active.single;
      expect(observer.observed, [trigger, other]);
      observers.intersect(trigger);
      expect(log, ['1', '2']);
      removers[0]();
      expect(observer.observed, [trigger, other]);
      removers[1]();
      expect(observer.observed, [other]);
      expect(observer.disconnected, isFalse);
      removers[2]();
      expect(observer.disconnected, isTrue);
    });

    test('has an observer for each set of options', () {
      final options = <Map<String, Object?>?>[
        {'rootMargin': '123px', 'threshold': 59},
        {'rootMargin': '123px', 'threshold': 59},
        {'rootMargin': '321px', 'threshold': 59},
        {'rootMargin': '123px', 'threshold': [0, 1]},
        {'scrollMargin': '123px'},
        {'scrollMargin': '321px'},
        {'scrollMargin': '321px'},
        null,
      ];
      final removers = [for (final o in options) triggers.onViewport(trigger, () {}, o)];
      expect(observers.active, hasLength(6));
      JSAny? option(int i, String name) => observers.active[i].options?[name];
      expect((option(0, 'rootMargin') as JSString).toDart, '123px');
      expect((option(0, 'threshold') as JSNumber).toDartInt, 59);
      expect((option(2, 'threshold') as JSArray<JSNumber>).toDart.map((t) => t.toDartInt), [0, 1]);
      expect((option(3, 'scrollMargin') as JSString).toDart, '123px');
      expect(observers.active.last.options, isNull);
      for (final remove in removers) {
        remove();
      }
      expect(observers.active.every((o) => o.disconnected), isTrue);
    });
  });

  test('on viewport runs with the observers of the browser', () async {
    final seen = Completer<void>();
    final remove = triggers.onViewport(trigger, seen.complete, null);
    await seen.future;
    remove();
  });

  group('the idle service', () {
    test('runs callbacks with the deadline of the browser', () async {
      final service = PlatformIdle.create();
      final done = Completer<IdleDeadline?>();
      service.requestOnIdle(([deadline]) => done.complete(deadline), timeout: 100);
      final deadline = (await done.future)!;
      expect(deadline.timeRemaining(), greaterThanOrEqualTo(0));
      expect(deadline.didTimeout, isA<bool>());
    });

    test('cancels them', () async {
      final service = PlatformIdle.create();
      final log = <String>[];
      service.cancelOnIdle(service.requestOnIdle(([_]) => log.add('cancelled')));
      final done = Completer<void>();
      service.requestOnIdle(([_]) => done.complete());
      await done.future;
      expect(log, isEmpty);
    });
  });
}

/// The default `IDLE_SERVICE`.
abstract final class PlatformIdle {
  static IdleService create() => IDLE_SERVICE.factory!();
}
