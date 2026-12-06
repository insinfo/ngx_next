// Port of angular/packages/core/primitives/event-dispatch/test/event_dispatcher_test.ts
@TestOn('browser')
library;

import 'package:ngx_next/src/core/primitives/event_dispatch/event_dispatcher.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/event_info.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'browser_test_utils.dart';

const String domContent = '''
<div id="click-container">
  <div id="click-action-element" jsaction="click:handleClick">
    <div id="click-target-element"></div>
  </div>
</div>

<div id="bubbling-container">
  <div id="bubbling-third-action-element" jsaction="click:thirdHandleClick">
    <div id="bubbling-second-action-element" jsaction="click:secondHandleClick">
      <div id="bubbling-first-action-element" jsaction="click:firstHandleClick">
        <div id="bubbling-target-element"></div>
      </div>
    </div>
  </div>
</div>
''';

EventInfoWrapper createTestEventInfoWrapper({
  String eventType = 'click',
  web.Event? event,
  web.Element? targetElement,
  web.Element? container,
  num timestamp = 0,
  bool? isReplay,
}) {
  return EventInfoWrapper(
    createEventInfo(
      event: event ?? createClickEvent(),
      eventType: eventType,
      targetElement:
          targetElement ?? getRequiredElementById('click-target-element'),
      container: container ?? getRequiredElementById('click-container'),
      timestamp: timestamp,
      isReplay: isReplay,
    ),
  );
}

/// Records `(event, actionName)` calls (Angular: a jasmine spy).
final class DispatchDelegateSpy {
  DispatchDelegateSpy([this.fake]);

  final void Function(web.Event event)? fake;

  final List<(web.Event, String)> calls = <(web.Event, String)>[];

  void call(web.Event event, String actionName) {
    calls.add((event, actionName));
    fake?.call(event);
  }
}

/// Lets the microtask-scheduled replay run (Angular: `await Promise.resolve()`).
Future<void> flushReplay() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() {
    setBodyHtml(domContent);
  });

  test('dispatches to dispatchDelegate', () {
    final dispatchDelegate = DispatchDelegateSpy((event) {
      expect(
        event.currentTarget,
        getRequiredElementById('click-action-element'),
      );
    });
    final dispatcher = EventDispatcher(dispatchDelegate.call);
    final eventInfoWrapper = createTestEventInfoWrapper();

    dispatcher.dispatch(eventInfoWrapper.eventInfo);

    expect(dispatchDelegate.calls, [
      (eventInfoWrapper.getEvent(), 'handleClick'),
    ]);
  });

  test('replays to dispatchDelegate', () async {
    final dispatchDelegate = DispatchDelegateSpy((event) {
      expect(
        event.currentTarget,
        getRequiredElementById('click-action-element'),
      );
      expect(event.target, getRequiredElementById('click-target-element'));
      expect(event.eventPhase, EventPhase.replay);
      expect(() => event.preventDefault(), throwsA(isA<StateError>()));
      expect(() => event.composedPath(), throwsA(isA<StateError>()));
    });
    final dispatcher = EventDispatcher(dispatchDelegate.call);
    final eventInfoWrapper = createTestEventInfoWrapper(isReplay: true);

    dispatcher.dispatch(eventInfoWrapper.eventInfo);

    await flushReplay();

    expect(dispatchDelegate.calls, [
      (eventInfoWrapper.getEvent(), 'handleClick'),
    ]);
  });

  group('bubbling', () {
    void expectBubbledToAllThree(
      DispatchDelegateSpy dispatchDelegate,
      List<web.EventTarget?> currentTargets,
      EventInfoWrapper eventInfoWrapper,
    ) {
      expect(dispatchDelegate.calls, hasLength(3));
      expect(dispatchDelegate.calls, [
        (eventInfoWrapper.getEvent(), 'firstHandleClick'),
        (eventInfoWrapper.getEvent(), 'secondHandleClick'),
        (eventInfoWrapper.getEvent(), 'thirdHandleClick'),
      ]);
      expect(currentTargets, [
        getRequiredElementById('bubbling-first-action-element'),
        getRequiredElementById('bubbling-second-action-element'),
        getRequiredElementById('bubbling-third-action-element'),
      ]);
    }

    test('dispatches to multiple elements', () {
      final container = getRequiredElementById('bubbling-container');
      final targetElement = getRequiredElementById('bubbling-target-element');
      final currentTargets = <web.EventTarget?>[];
      final dispatchDelegate = DispatchDelegateSpy((event) {
        currentTargets.add(event.currentTarget);
      });
      final dispatcher = EventDispatcher(dispatchDelegate.call);
      final eventInfoWrapper = createTestEventInfoWrapper(
        container: container,
        targetElement: targetElement,
      );

      dispatcher.dispatch(eventInfoWrapper.eventInfo);

      expectBubbledToAllThree(
          dispatchDelegate, currentTargets, eventInfoWrapper);
    });

    test('dispatches to multiple elements in replay', () async {
      final container = getRequiredElementById('bubbling-container');
      final targetElement = getRequiredElementById('bubbling-target-element');
      final currentTargets = <web.EventTarget?>[];
      final dispatchDelegate = DispatchDelegateSpy((event) {
        currentTargets.add(event.currentTarget);
      });
      final dispatcher = EventDispatcher(dispatchDelegate.call);
      final eventInfoWrapper = createTestEventInfoWrapper(
        container: container,
        targetElement: targetElement,
        isReplay: true,
      );

      dispatcher.dispatch(eventInfoWrapper.eventInfo);

      await flushReplay();

      expectBubbledToAllThree(
          dispatchDelegate, currentTargets, eventInfoWrapper);
    });

    for (final (name, isReplay, stop) in [
      ('`stopPropagation` is called', false, 'stopPropagation'),
      ('`stopPropagation` is called in replay', true, 'stopPropagation'),
      (
        '`stopImmediatePropagation` is called',
        false,
        'stopImmediatePropagation'
      ),
    ]) {
      test('stops dispatch if $name', () async {
        final container = getRequiredElementById('bubbling-container');
        final targetElement = getRequiredElementById('bubbling-target-element');
        final currentTargets = <web.EventTarget?>[];
        final dispatchDelegate = DispatchDelegateSpy((event) {
          currentTargets.add(event.currentTarget);
          if (stop == 'stopPropagation') {
            event.stopPropagation();
          } else {
            event.stopImmediatePropagation();
          }
        });
        final dispatcher = EventDispatcher(dispatchDelegate.call);
        final eventInfoWrapper = createTestEventInfoWrapper(
          container: container,
          targetElement: targetElement,
          isReplay: isReplay ? true : null,
        );

        dispatcher.dispatch(eventInfoWrapper.eventInfo);

        if (isReplay) await flushReplay();

        expect(dispatchDelegate.calls, [
          (eventInfoWrapper.getEvent(), 'firstHandleClick'),
        ]);
        expect(currentTargets, [
          getRequiredElementById('bubbling-first-action-element'),
        ]);
      });
    }
  });
}
