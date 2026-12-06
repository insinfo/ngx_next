// Port of angular/packages/core/primitives/event-dispatch/test/eventcontract_test.ts
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/src/core/primitives/event_dispatch/bootstrap_global.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/earlyeventcontract.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/event_contract_container.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/event_info.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/event_type.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/eventcontract.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/restriction.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'browser_test_utils.dart';

const String domContent = '''
<div id="container"></div>

<div id="click-container">
  <div id="click-action-element" jsaction="handleClick">
    <div id="click-target-element"></div>
  </div>
</div>

<div id="animationend-container">
  <div id="animationend-action-element" jsaction="animationend:handleAnimationEnd">
    <div id="animationend-target-element"></div>
  </div>
</div>

<div id="anchor-click-container">
  <a id="anchor-click-action-element" href="javascript:void(0);" jsaction="handleClick">
    <span id="anchor-click-target-element"></span>
  </a>
</div>

<div id="nested-outer-container">
  <div id="nested-outer-action-element" jsaction="outerHandleClick">
    <div id="nested-outer-target-element">
      <div id="nested-inner-container">
        <div id="nested-inner-action-element" jsaction="innerHandleClick">
          <div id="nested-inner-target-element"></div>
        </div>
      </div>
    </div>
  </div>
</div>

<div id="mouseleave-container">
  <div id="mouseleave-action-element" jsaction="mouseleave:handleMouseLeave">
    <div id="mouseleave-target-element"></div>
  </div>
</div>

<div id="focus-container">
  <div id="focus-action-element" jsaction="focus:handleFocus">
    <button id="focus-target-element">Focus Button</button>
  </div>
</div>
''';

/// Records the `EventInfo`s passed to an `EventContract` dispatcher
/// (Angular: `jasmine.createSpy<Dispatcher>('dispatcher')`).
final class DispatcherSpy {
  final List<EventInfo> calls = <EventInfo>[];

  void call(EventInfo eventInfo) => calls.add(eventInfo);

  EventInfoWrapper get lastEventInfoWrapper => EventInfoWrapper(calls.last);
}

/// Counts `cleanUp` calls (Angular: `spyOn(manager, 'cleanUp')`).
final class CountingEventContractContainer extends EventContractContainer {
  CountingEventContractContainer(super.element);

  int cleanUpCount = 0;

  @override
  void cleanUp() {
    cleanUpCount++;
    super.cleanUp();
  }
}

EventContract createEventContract({
  required EventContractContainerManager eventContractContainerManager,
  required List<Object> eventTypes,
  DispatcherSpy? dispatcher,
}) {
  final eventContract = EventContract(eventContractContainerManager);
  for (final eventType in eventTypes) {
    if (eventType is String) {
      eventContract.addEvent(eventType);
    } else {
      final [aliasedEventType, aliasEventType] = eventType as List<String>;
      eventContract.addEvent(aliasedEventType, aliasEventType);
    }
  }
  if (dispatcher != null) {
    eventContract.registerDispatcher(
      dispatcher.call,
      Restriction.iAmTheJsactionFramework,
    );
  }
  return eventContract;
}

EarlyJsactionData? get windowEjsa => EarlyJsactionDataContainer.window().ejsa;

web.Element get documentElement => web.document.documentElement!;

void main() {
  setUp(() {
    setBodyHtml(domContent);
    EventContract.mouseSpecialSupport = false;
  });

  test('adds event listener to added containers', () {
    final container = getRequiredElementById('container');
    final addEventListenerSpy = spyOnMethod(container, 'addEventListener');

    final eventContractContainerManager = EventContractContainer(container);
    final eventContract = createEventContract(
      eventContractContainerManager: eventContractContainerManager,
      eventTypes: [],
    );

    expect(addEventListenerSpy.callCount, 0);

    eventContract.addEvent('click');

    final registeredEventTypes = [
      for (final args in addEventListenerSpy.calls)
        (args[0] as JSString).toDart,
    ];
    expect(registeredEventTypes, ['click']);
  });

  test('adds event listener for aliased event', () {
    final container = getRequiredElementById('container');
    final addEventListenerSpy = spyOnMethod(container, 'addEventListener');

    final eventContract = createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: [],
    );
    eventContract.addEvent('animationend', 'webkitanimationend');

    final registeredEventTypes = [
      for (final args in addEventListenerSpy.calls)
        (args[0] as JSString).toDart,
    ];
    expect(registeredEventTypes, ['webkitanimationend']);
  });

  test('adds event listener without passive option', () {
    final container = getRequiredElementById('container');
    final addEventListenerSpy = spyOnMethod(container, 'addEventListener');

    final eventContract = createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: [],
    );
    eventContract.addEvent('touchstart');

    expect(addEventListenerSpy.callCount, 1);
    final args = addEventListenerSpy.calls.single;
    expect((args[0] as JSString).toDart, 'touchstart');
    expect(args[1].typeofEquals('function'), isTrue);
    expect((args[2] as JSBoolean).toDart, isFalse);
  });

  for (final passive in [false, true]) {
    test('adds event listener for passive:$passive event', () {
      final container = getRequiredElementById('container');
      final addEventListenerSpy = spyOnMethod(container, 'addEventListener');

      final eventContract = createEventContract(
        eventContractContainerManager: EventContractContainer(container),
        eventTypes: [],
      );
      eventContract.addEvent('touchstart', '', passive);

      expect(addEventListenerSpy.callCount, 1);
      final args = addEventListenerSpy.calls.single;
      expect((args[0] as JSString).toDart, 'touchstart');
      expect(args[1].typeofEquals('function'), isTrue);
      final options = args[2] as JSObject;
      expect((options['capture'] as JSBoolean).toDart, isFalse);
      expect((options['passive'] as JSBoolean).toDart, passive);
    });
  }

  test('queues events until dispatcher is registered', () {
    final container = getRequiredElementById('click-container');
    final targetElement = getRequiredElementById('click-target-element');

    final eventContract = createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: ['click'],
    );

    final clickEvent = dispatchMouseEvent(targetElement).event;

    final dispatcher = DispatcherSpy();
    eventContract.registerDispatcher(
      dispatcher.call,
      Restriction.iAmTheJsactionFramework,
    );

    expect(dispatcher.calls, hasLength(1));
    final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
    expect(eventInfoWrapper.getEventType(), EventType.click);
    expect(eventInfoWrapper.getEvent(), clickEvent);
    expect(eventInfoWrapper.getTargetElement(), targetElement);
    expect(eventInfoWrapper.getAction(), isNull);
    expect(eventInfoWrapper.getIsReplay(), isTrue);
  });

  test('dispatches event', () {
    final container = getRequiredElementById('click-container');
    final targetElement = getRequiredElementById('click-target-element');

    final dispatcher = DispatcherSpy();
    createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: ['click'],
      dispatcher: dispatcher,
    );

    final clickEvent = dispatchMouseEvent(targetElement).event;

    expect(dispatcher.calls, hasLength(1));
    final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
    expect(eventInfoWrapper.getEventType(), EventType.click);
    expect(eventInfoWrapper.getEvent(), clickEvent);
    expect(eventInfoWrapper.getTargetElement(), targetElement);
    expect(eventInfoWrapper.getAction(), isNull);
    expect(eventInfoWrapper.getIsReplay(), isNull);
  });

  // Angular only runs this when `window.onwebkitanimationend` is truthy (it is
  // `null` in Chrome, so Angular effectively skips it there). The aliasing
  // does not depend on browser support, so the port always runs it with a
  // plain `Event` of the prefixed type.
  test('dispatches event for `webkitanimationend` alias event type', () {
    final container = getRequiredElementById('animationend-container');
    final targetElement = getRequiredElementById('animationend-target-element');

    final dispatcher = DispatcherSpy();
    createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: [
        ['animationend', 'webkitanimationend'],
      ],
      dispatcher: dispatcher,
    );

    final animationEndEvent = web.Event(
      'webkitanimationend',
      web.EventInit(bubbles: true, cancelable: true),
    );
    targetElement.dispatchEvent(animationEndEvent);

    expect(dispatcher.calls, hasLength(1));
    final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
    expect(eventInfoWrapper.getEventType(), 'animationend');
    expect(eventInfoWrapper.getEvent(), animationEndEvent);
    expect(eventInfoWrapper.getTargetElement(), targetElement);
    expect(eventInfoWrapper.getAction(), isNull);
  });

  test('cleanUp removes all event listeners and containers', () {
    final container = getRequiredElementById('click-container');
    final removeEventListenerSpy = spyOnMethod(
      container,
      'removeEventListener',
      callThrough: true,
    );
    final actionElement = getRequiredElementById('click-action-element');

    final dispatcher = DispatcherSpy();
    final eventContractContainerManager =
        CountingEventContractContainer(container);
    final eventContract = createEventContract(
      eventContractContainerManager: eventContractContainerManager,
      eventTypes: ['click'],
      dispatcher: dispatcher,
    );

    eventContract.cleanUp();
    // Should not add the click listener back.
    eventContract.addEvent('click');

    actionElement.click();

    expect(dispatcher.calls, isEmpty);
    expect(eventContract.handler('click'), isNull);
    expect(removeEventListenerSpy.callCount, 1);
    expect(eventContractContainerManager.cleanUpCount, 1);
  });

  test('exposes event handlers with `handler()`', () {
    final container = getRequiredElementById('click-container');
    final targetElement = getRequiredElementById('click-target-element');

    final dispatcher = DispatcherSpy();
    final eventContract = createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: ['click'],
      dispatcher: dispatcher,
    );

    final clickEvent = dispatchMouseEvent(targetElement).event;
    // Clear normal dispatcher calls.
    dispatcher.calls.clear();

    final clickHandler = eventContract.handler(EventType.click);
    expect(clickHandler, isNotNull);

    clickHandler!('click', clickEvent, container);

    expect(dispatcher.calls, hasLength(1));
    final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
    expect(eventInfoWrapper.getEventType(), EventType.click);
    expect(eventInfoWrapper.getEvent(), clickEvent);
    expect(eventInfoWrapper.getTargetElement(), targetElement);
    expect(eventInfoWrapper.getAction(), isNull);
  });

  test('has no event handlers with `handler()` for unregistered event type',
      () {
    final container = getRequiredElementById('click-container');

    final eventContract = createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: [],
    );

    expect(eventContract.handler(EventType.click), isNull);
  });

  test('does not prevent default for click on anchor without dispatcher', () {
    final container = getRequiredElementById('anchor-click-container');
    final targetElement = getRequiredElementById('anchor-click-target-element');

    createEventContract(
      eventContractContainerManager: EventContractContainer(container),
      eventTypes: ['click'],
    );

    final clickEvent = dispatchMouseEvent(targetElement);

    expect(clickEvent.preventDefault.callCount, 0);
  });

  group('early events', () {
    test('early events are dispatched', () {
      final container = getRequiredElementById('click-container');
      final targetElement = getRequiredElementById('click-target-element');

      final removeEventListenerSpy = spyOnMethod(
        documentElement,
        'removeEventListener',
        callThrough: true,
      );
      final earlyEventContract = EarlyEventContract();
      earlyEventContract.addEvents(['click']);

      final clickEvent = dispatchMouseEvent(targetElement).event;

      final earlyJsactionData = windowEjsa;
      expect(earlyJsactionData, isNotNull);
      expect(earlyJsactionData!.q.length, 1);
      expect(earlyJsactionData.q[0].event, clickEvent);

      final dispatcher = DispatcherSpy();
      final eventContract = createEventContract(
        eventContractContainerManager: EventContractContainer(container),
        eventTypes: ['click'],
        dispatcher: dispatcher,
      );

      eventContract.replayEarlyEvents();

      expect(windowEjsa, isNull);
      expect(globalContext.has('_ejsa'), isFalse);
      expect(removeEventListenerSpy.callCount, 1);
      expect(dispatcher.calls, hasLength(1));
      final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
      expect(eventInfoWrapper.getEventType(), 'click');
      expect(eventInfoWrapper.getEvent(), clickEvent);
      expect(eventInfoWrapper.getTargetElement(), targetElement);
      expect(eventInfoWrapper.getAction(), isNull);
    });

    test('early capture events are dispatched', () {
      final container = getRequiredElementById('focus-container');
      final targetElement = getRequiredElementById('focus-target-element');
      final replaySink = EarlyJsactionDataContainer(JSObject());
      final removeEventListenerSpy = spyOnMethod(
        container,
        'removeEventListener',
        callThrough: true,
      );

      final earlyEventContract = EarlyEventContract(replaySink, container);
      earlyEventContract.addEvents(['focus'], true);

      targetElement.focus();

      final earlyJsactionData = replaySink.ejsa;
      expect(earlyJsactionData, isNotNull);
      expect(earlyJsactionData!.q.length, 1);
      expect(earlyJsactionData.q[0].event.type, 'focus');

      final dispatcher = DispatcherSpy();
      final eventContract = createEventContract(
        eventContractContainerManager: EventContractContainer(container),
        eventTypes: ['focus'],
        dispatcher: dispatcher,
      );

      eventContract.replayEarlyEvents(replaySink.ejsa);

      expect(removeEventListenerSpy.callCount, 1);
      expect(dispatcher.calls, hasLength(1));
      final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
      expect(eventInfoWrapper.getEventType(), 'focus');
      expect(eventInfoWrapper.getEvent().type, 'focus');
      expect(eventInfoWrapper.getTargetElement(), targetElement);
      expect(eventInfoWrapper.getAction(), isNull);
    });

    test('early events are dispatched when target is cleared', () {
      final container = getRequiredElementById('click-container');
      final targetElement = getRequiredElementById('click-target-element');

      final removeEventListenerSpy = spyOnMethod(
        documentElement,
        'removeEventListener',
        callThrough: true,
      );
      final earlyEventContract = EarlyEventContract();
      earlyEventContract.addEvents(['click']);

      final clickEvent = dispatchMouseEvent(targetElement).event;

      final earlyJsactionData = windowEjsa;
      expect(earlyJsactionData, isNotNull);
      expect(earlyJsactionData!.q.length, 1);
      expect(earlyJsactionData.q[0].event, clickEvent);

      // Emulating browser behavior of clearing target after dispatch.
      defineProperty(clickEvent, 'target', null);

      final dispatcher = DispatcherSpy();
      final eventContract = createEventContract(
        eventContractContainerManager: EventContractContainer(container),
        eventTypes: ['click'],
        dispatcher: dispatcher,
      );

      eventContract.replayEarlyEvents();

      expect(windowEjsa, isNull);
      expect(removeEventListenerSpy.callCount, 1);
      expect(dispatcher.calls, hasLength(1));
      final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
      expect(eventInfoWrapper.getEventType(), 'click');
      expect(eventInfoWrapper.getEvent(), clickEvent);
      expect(eventInfoWrapper.getTargetElement(), targetElement);
      expect(eventInfoWrapper.getAction(), isNull);
    });

    group('non-bubbling mouse events', () {
      setUp(() {
        EventContract.mouseSpecialSupport = true;
      });
      tearDown(() {
        EventContract.mouseSpecialSupport = false;
      });

      test('early mouseout dispatched as mouseleave and mouseout', () {
        final container = getRequiredElementById('mouseleave-container');
        final targetElement =
            getRequiredElementById('mouseleave-target-element');

        final removeEventListenerSpy = spyOnMethod(
          documentElement,
          'removeEventListener',
          callThrough: true,
        );
        final early = EarlyEventContract();
        early.addEvents(['mouseout']);

        final mouseOutEvent = dispatchMouseEvent(
          targetElement,
          type: 'mouseout',
          // Indicates that the mouse entered the container and exited the
          // target element.
          relatedTarget: container,
        ).event;

        final earlyJsactionData = windowEjsa;
        expect(earlyJsactionData, isNotNull);
        expect(earlyJsactionData!.q.length, 1);
        expect(earlyJsactionData.q[0].event, mouseOutEvent);

        final dispatcher = DispatcherSpy();
        final eventContract = createEventContract(
          eventContractContainerManager: EventContractContainer(container),
          eventTypes: ['mouseout', 'mouseleave'],
          dispatcher: dispatcher,
        );

        eventContract.replayEarlyEvents();

        expect(windowEjsa, isNull);
        expect(removeEventListenerSpy.callCount, 1);
        expect(dispatcher.calls, hasLength(2));
        final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
        expect(eventInfoWrapper.getEventType(), 'mouseleave');
        final syntheticMouseEvent = eventInfoWrapper.getEvent();
        expect(syntheticMouseEvent.type, 'mouseout');
        expect(syntheticMouseEvent.target, targetElement);
        expect(eventInfoWrapper.getTargetElement(), targetElement);
        expect(eventInfoWrapper.getAction(), isNull);
      });

      test('early mouseout dispatched as only mouseleave', () {
        final container = getRequiredElementById('mouseleave-container');
        final targetElement =
            getRequiredElementById('mouseleave-target-element');

        final removeEventListenerSpy = spyOnMethod(
          documentElement,
          'removeEventListener',
          callThrough: true,
        );
        final early = EarlyEventContract();
        early.addEvents(['mouseout']);

        final mouseOutEvent = dispatchMouseEvent(
          targetElement,
          type: 'mouseout',
          // Indicates that the mouse entered the container and exited the
          // target element.
          relatedTarget: container,
        ).event;

        final earlyJsactionData = windowEjsa;
        expect(earlyJsactionData, isNotNull);
        expect(earlyJsactionData!.q.length, 1);
        expect(earlyJsactionData.q[0].event, mouseOutEvent);

        final dispatcher = DispatcherSpy();
        final eventContract = createEventContract(
          eventContractContainerManager: EventContractContainer(container),
          eventTypes: ['mouseleave'],
          dispatcher: dispatcher,
        );

        eventContract.replayEarlyEvents();

        expect(windowEjsa, isNull);
        expect(removeEventListenerSpy.callCount, 1);
        expect(dispatcher.calls, hasLength(1));
        final eventInfoWrapper = dispatcher.lastEventInfoWrapper;
        expect(eventInfoWrapper.getEventType(), 'mouseleave');
        final syntheticMouseEvent = eventInfoWrapper.getEvent();
        expect(syntheticMouseEvent.type, 'mouseout');
        expect(syntheticMouseEvent.target, targetElement);
        expect(eventInfoWrapper.getTargetElement(), targetElement);
        expect(eventInfoWrapper.getAction(), isNull);
      });
    });

    test('clearing the global early event contract removes its event listeners',
        () {
      final targetElement = getRequiredElementById('click-target-element');
      bootstrapGlobalEarlyEventContract(['click'], []);
      final earlyJsactionData = windowEjsa!;

      dispatchMouseEvent(targetElement);
      clearGlobalEarlyEventContract();
      dispatchMouseEvent(targetElement);

      expect(windowEjsa, isNull);
      expect(earlyJsactionData.q.length, 1);
    });
  });
}
