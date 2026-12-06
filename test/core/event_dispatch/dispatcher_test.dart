// Port of angular/packages/core/primitives/event-dispatch/test/dispatcher_test.ts
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/src/core/primitives/event_dispatch/a11y_click.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/action_resolver.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/cache.dart'
    as cache;
import 'package:ngx_next/src/core/primitives/event_dispatch/dispatcher.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/event_contract_container.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/event_info.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/eventcontract.dart';
import 'package:ngx_next/src/core/primitives/event_dispatch/property.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'browser_test_utils.dart';

const String domContent = '''
<div id="click-container">
  <div id="click-action-element" jsaction="handleClick">
    <div id="click-target-element"></div>
  </div>
</div>

<div id="keydown-container">
  <div id="keydown-action-element" jsaction="keydown:handleKeydown">
    <div id="keydown-target-element"></div>
  </div>
</div>

<div id="self-click-container">
  <div id="self-click-target-element" jsaction="handleClick"></div>
</div>

<div id="parent-and-child-container">
  <div>
    <div jsaction="parentHandleClick">
      <div id="parent-and-child-action-element" jsaction="childHandleClick">
        <div id="parent-and-child-target-element"></div>
      </div>
    </div>
  </div>
</div>

<div id="owner-click-container">
  <div id="owner-click-action-element" jsaction="ownerHandleClick">
  </div>
  <div id="owner-click-target-element">
  </div>
</div>

<div id="clickmod-container">
  <div id="clickmod-action-element" jsaction="clickmod:handleClickMod">
    <div id="clickmod-target-element"></div>
  </div>
</div>

<div id="trailing-semicolon-container">
  <div id="trailing-semicolon-action-element" jsaction="handleClick;">
    <div id="trailing-semicolon-target-element"></div>
  </div>
</div>

<div id="no-action-name-container">
  <div id="no-action-name-action-element" jsaction="keydown:;;keyup:">
    <div id="no-action-name-target-element"></div>
  </div>
</div>

<div id="shadow-dom-container">
  <div id="shadow-dom-action-element" jsaction="handleClick">
  </div>
</div>

<div id="anchor-click-container">
  <a id="anchor-click-action-element" href="javascript:void(0);" jsaction="handleClick">
    <span id="anchor-click-target-element"></span>
  </a>
</div>

<div id="a11y-click-container">
  <div id="a11y-click-action-element" jsaction="handleClick">
    <div id="a11y-click-target-element" tabindex="0"></div>
  </a>
</div>

<div id="a11y-clickonly-container">
  <div id="a11y-clickonly-action-element" jsaction="clickonly:handleClickOnly">
    <div id="a11y-clickonly-target-element" tabindex="0"></div>
  </a>
</div>

<div id="a11y-click-clickonly-container">
  <div id="a11y-click-clickonly-action-element" jsaction="clickonly:handleClickOnly;click:handleClick">
    <div id="a11y-click-clickonly-target-element" tabindex="0"></div>
  </a>
</div>

<div id="anchor-clickmod-container">
  <a id="anchor-clickmod-action-element" href="javascript:void(0);" jsaction="clickmod: handleClickMod">
    <span id="anchor-clickmod-target-element"></span>
  </a>
</div>

<div id="clickmod-container">
  <div id="clickmod-action-element" jsaction="clickmod:handleClickMod">
    <div id="clickmod-target-element"></div>
  </div>
</div>

<div id="a11y-anchor-click-container">
  <a id="a11y-anchor-click-action-element" href="javascript:void(0);" jsaction="handleClick">
    <span id="a11y-anchor-click-target-element" tabindex="0"></span>
  </a>
</div>


<div id="mouseenter-container">
  <div id="mouseenter-action-element" jsaction="mouseenter:handleMouseEnter">
    <div id="mouseenter-target-element"></div>
  </div>
</div>

<div id="mouseleave-container">
  <div id="mouseleave-action-element" jsaction="mouseleave:handleMouseLeave">
    <div id="mouseleave-target-element"></div>
  </div>
</div>

<div id="pointerenter-container">
  <div id="pointerenter-action-element" jsaction="pointerenter:handlePointerEnter">
    <div id="pointerenter-target-element"></div>
  </div>
</div>

<div id="pointerleave-container">
  <div id="pointerleave-action-element" jsaction="pointerleave:handlePointerLeave">
    <div id="pointerleave-target-element"></div>
  </div>
</div>
''';

EventContract createEventContract({
  required web.Element container,
  required List<String> eventTypes,
}) {
  final eventContract = EventContract(EventContractContainer(container));
  for (final eventType in eventTypes) {
    eventContract.addEvent(eventType);
  }
  return eventContract;
}

ActionInfo createTestActionInfo(
        {String name = 'handleClick', web.Element? element}) =>
    ActionInfo(
        name: name, element: element ?? web.document.createElement('div'));

EventInfoWrapper createTestEventInfoWrapper({bool? isReplay}) {
  return EventInfoWrapper(
    createEventInfo(
      event: createClickEvent(),
      eventType: 'click',
      targetElement: web.document.createElement('div'),
      container: web.document.createElement('div'),
      timestamp: 0,
      action: createTestActionInfo(),
      isReplay: isReplay,
    ),
  );
}

/// Records the wrappers passed to the dispatch delegate.
final class DispatchDelegateSpy {
  final List<EventInfoWrapper> calls = <EventInfoWrapper>[];

  void call(EventInfoWrapper eventInfoWrapper) => calls.add(eventInfoWrapper);

  EventInfoWrapper get mostRecent => calls.last;
}

Dispatcher createDispatcher({
  required DispatchDelegateSpy dispatchDelegate,
  EventContract? eventContract,
  Replayer? eventReplayer,
  bool a11yClickSupport = false,
  bool syntheticMouseEventSupport = false,
}) {
  final actionResolver = ActionResolver(
    syntheticMouseEventSupport: syntheticMouseEventSupport,
  );
  if (a11yClickSupport) {
    actionResolver.addA11yClickSupport(
      updateEventInfoForA11yClick,
      preventDefaultForA11yClick,
      populateClickOnlyAction,
    );
  }
  final dispatcher = Dispatcher(
    dispatchDelegate.call,
    actionResolver: actionResolver,
    eventReplayer: eventReplayer,
  );
  if (eventContract != null) {
    registerDispatcher(eventContract, dispatcher);
  }
  return dispatcher;
}

void expectDispatched(
  DispatchDelegateSpy dispatchDelegate, {
  required String eventType,
  required web.Event event,
  required web.Element targetElement,
  String? actionName,
  web.Element? actionElement,
}) {
  expect(dispatchDelegate.calls, hasLength(1));
  final eventInfoWrapper = dispatchDelegate.mostRecent;
  expect(eventInfoWrapper.getEventType(), eventType);
  expect(eventInfoWrapper.getEvent(), event);
  expect(eventInfoWrapper.getTargetElement(), targetElement);
  if (actionName == null) {
    expect(eventInfoWrapper.getAction(), isNull);
  } else {
    expect(eventInfoWrapper.getAction()?.name, actionName);
    expect(eventInfoWrapper.getAction()?.element, actionElement);
  }
}

/// Lets the microtask-scheduled replay run (Angular: `await Promise.resolve()`).
Future<void> flushReplay() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() {
    setBodyHtml(domContent);
  });

  test('dispatches event', () {
    final container = getRequiredElementById('click-container');
    final actionElement = getRequiredElementById('click-action-element');
    final targetElement = getRequiredElementById('click-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'handleClick',
      actionElement: actionElement,
    );
  });

  test('dispatches event when targetElement is actionElement', () {
    final container = getRequiredElementById('self-click-container');
    final targetElement = getRequiredElementById('self-click-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'handleClick',
      actionElement: targetElement,
    );
  });

  test('dispatch event to child and ignore parent', () {
    final container = getRequiredElementById('parent-and-child-container');
    final actionElement =
        getRequiredElementById('parent-and-child-action-element');
    final targetElement =
        getRequiredElementById('parent-and-child-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'childHandleClick',
      actionElement: actionElement,
    );
  });

  test('dispatch event through owner', () {
    final container = getRequiredElementById('owner-click-container');
    final actionElement = getRequiredElementById('owner-click-action-element');
    final targetElement = getRequiredElementById('owner-click-target-element');
    targetElement.setProperty(Property.owner.toJS, actionElement);

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'ownerHandleClick',
      actionElement: actionElement,
    );
  });

  test('dispatches modified click event', () {
    final container = getRequiredElementById('clickmod-container');
    final actionElement = getRequiredElementById('clickmod-action-element');
    final targetElement = getRequiredElementById('clickmod-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement, shiftKey: true).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'clickmod',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'handleClickMod',
      actionElement: actionElement,
    );
  });

  test('caches jsaction attribute', () {
    final container = getRequiredElementById('click-container');
    final actionElement = getRequiredElementById('click-action-element');
    final targetElement = getRequiredElementById('click-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    var clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'handleClick',
      actionElement: actionElement,
    );

    actionElement.setAttribute('jsaction', 'renamedHandleClick');
    dispatchDelegate.calls.clear();

    clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'handleClick',
      actionElement: actionElement,
    );
  });

  test('re-parses jsaction attribute if the action cache is cleared', () {
    final container = getRequiredElementById('click-container');
    final actionElement = getRequiredElementById('click-action-element');
    final targetElement = getRequiredElementById('click-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    var clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'handleClick',
      actionElement: actionElement,
    );

    actionElement.setAttribute('jsaction', 'renamedHandleClick');
    // Clear attribute cache.
    cache.clear(actionElement);
    dispatchDelegate.calls.clear();

    clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'renamedHandleClick',
      actionElement: actionElement,
    );
  });

  test('handles trailing semicolon in jsaction attribute', () {
    final container = getRequiredElementById('trailing-semicolon-container');
    final actionElement =
        getRequiredElementById('trailing-semicolon-action-element');
    final targetElement =
        getRequiredElementById('trailing-semicolon-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
      actionName: 'handleClick',
      actionElement: actionElement,
    );
  });

  test('handles jsaction attributes without action names, first action', () {
    final container = getRequiredElementById('no-action-name-container');
    final actionElement =
        getRequiredElementById('no-action-name-action-element');
    final targetElement =
        getRequiredElementById('no-action-name-target-element');

    final eventContract = createEventContract(
      container: container,
      eventTypes: ['click', 'keydown', 'keyup'],
    );
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final keydownEvent = dispatchKeyboardEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'keydown',
      event: keydownEvent,
      targetElement: targetElement,
      actionName: '',
      actionElement: actionElement,
    );
  });

  test('handles jsaction attributes without action names, last action', () {
    final container = getRequiredElementById('no-action-name-container');
    final actionElement =
        getRequiredElementById('no-action-name-action-element');
    final targetElement =
        getRequiredElementById('no-action-name-target-element');

    final eventContract = createEventContract(
      container: container,
      eventTypes: ['click', 'keydown', 'keyup'],
    );
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final keyupEvent =
        dispatchKeyboardEvent(targetElement, type: 'keyup').event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'keyup',
      event: keyupEvent,
      targetElement: targetElement,
      actionName: '',
      actionElement: actionElement,
    );
  });

  test('does not handle jsaction attributes without event type or action name',
      () {
    final container = getRequiredElementById('no-action-name-container');
    final targetElement =
        getRequiredElementById('no-action-name-target-element');

    final eventContract = createEventContract(
      container: container,
      eventTypes: ['click', 'keydown', 'keyup'],
    );
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement).event;

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent,
      targetElement: targetElement,
    );
  });

  test('dispatches event from shadow dom', () {
    final container = getRequiredElementById('shadow-dom-container');
    final actionElement = getRequiredElementById('shadow-dom-action-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final shadow = actionElement.attachShadow(web.ShadowRootInit(mode: 'open'));
    final shadowChild = web.document.createElement('div') as web.HTMLElement;
    shadow.appendChild(shadowChild);

    shadowChild.click();

    expect(dispatchDelegate.calls, hasLength(1));
    final eventInfoWrapper = dispatchDelegate.mostRecent;
    expect(eventInfoWrapper.getEventType(), 'click');
    // Target element is set to the host from the event.
    expect(eventInfoWrapper.getTargetElement(), actionElement);
    expect(eventInfoWrapper.getAction()?.name, 'handleClick');
    expect(eventInfoWrapper.getAction()?.element, actionElement);
  });

  test('replays to dispatchDelegate', () {
    final dispatchDelegate = DispatchDelegateSpy();
    final dispatcher = createDispatcher(dispatchDelegate: dispatchDelegate);
    final eventInfoWrappers = [
      createTestEventInfoWrapper(isReplay: true),
      createTestEventInfoWrapper(isReplay: true),
      createTestEventInfoWrapper(isReplay: true),
    ];

    for (final eventInfoWrapper in eventInfoWrappers) {
      dispatcher.dispatch(eventInfoWrapper.eventInfo);
    }

    expect(dispatchDelegate.calls, hasLength(3));
    for (var i = 0; i < eventInfoWrappers.length; i++) {
      expect(
          dispatchDelegate.calls[i].eventInfo, eventInfoWrappers[i].eventInfo);
    }
  });

  test('replays to event replayer', () async {
    final dispatchDelegate = DispatchDelegateSpy();
    final replayerCalls = <List<EventInfoWrapper>>[];
    final dispatcher = createDispatcher(
      dispatchDelegate: dispatchDelegate,
      eventReplayer: replayerCalls.add,
    );
    final eventInfoWrappers = [
      createTestEventInfoWrapper(isReplay: true),
      createTestEventInfoWrapper(isReplay: true),
      createTestEventInfoWrapper(isReplay: true),
    ];

    for (final eventInfoWrapper in eventInfoWrappers) {
      dispatcher.dispatch(eventInfoWrapper.eventInfo);
    }

    await flushReplay();

    expect(dispatchDelegate.calls, isEmpty);
    expect(replayerCalls, hasLength(1));
    expect(
      [for (final wrapper in replayerCalls.single) wrapper.eventInfo],
      [for (final wrapper in eventInfoWrappers) wrapper.eventInfo],
    );
  });

  test('prevents default for click on anchor child', () {
    final container = getRequiredElementById('anchor-click-container');
    final actionElement = getRequiredElementById('anchor-click-action-element');
    final targetElement = getRequiredElementById('anchor-click-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement);

    expectDispatched(
      dispatchDelegate,
      eventType: 'click',
      event: clickEvent.event,
      targetElement: targetElement,
      actionName: 'handleClick',
      actionElement: actionElement,
    );
    expect(clickEvent.preventDefault.callCount, greaterThan(0));
  });

  test('prevents default for modified click on anchor child', () {
    final container = getRequiredElementById('anchor-clickmod-container');
    final actionElement =
        getRequiredElementById('anchor-clickmod-action-element');
    final targetElement =
        getRequiredElementById('anchor-clickmod-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement, shiftKey: true);

    expectDispatched(
      dispatchDelegate,
      eventType: 'clickmod',
      event: clickEvent.event,
      targetElement: targetElement,
      actionName: 'handleClickMod',
      actionElement: actionElement,
    );
    expect(clickEvent.preventDefault.callCount, greaterThan(0));
  });

  test('does not prevent default for modified click on non-anchor child', () {
    final container = getRequiredElementById('clickmod-container');
    final actionElement = getRequiredElementById('clickmod-action-element');
    final targetElement = getRequiredElementById('clickmod-target-element');

    final eventContract =
        createEventContract(container: container, eventTypes: ['click']);
    final dispatchDelegate = DispatchDelegateSpy();
    createDispatcher(
        dispatchDelegate: dispatchDelegate, eventContract: eventContract);

    final clickEvent = dispatchMouseEvent(targetElement, shiftKey: true);

    expectDispatched(
      dispatchDelegate,
      eventType: 'clickmod',
      event: clickEvent.event,
      targetElement: targetElement,
      actionName: 'handleClickMod',
      actionElement: actionElement,
    );
    expect(clickEvent.preventDefault.callCount, 0);
  });

  group('a11y click', () {
    test('dispatches keydown as click event', () {
      final container = getRequiredElementById('a11y-click-container');
      final actionElement = getRequiredElementById('a11y-click-action-element');
      final targetElement = getRequiredElementById('a11y-click-target-element');

      final eventContract = createEventContract(
        container: container,
        eventTypes: ['click', 'keydown'],
      );
      final dispatchDelegate = DispatchDelegateSpy();
      createDispatcher(
        dispatchDelegate: dispatchDelegate,
        eventContract: eventContract,
        a11yClickSupport: true,
      );

      final keydownEvent =
          dispatchKeyboardEvent(targetElement, key: 'Enter').event;

      expectDispatched(
        dispatchDelegate,
        eventType: 'click',
        event: keydownEvent,
        targetElement: targetElement,
        actionName: 'handleClick',
        actionElement: actionElement,
      );
    });

    test('dispatches keydown event', () {
      final container = getRequiredElementById('keydown-container');
      final actionElement = getRequiredElementById('keydown-action-element');
      final targetElement = getRequiredElementById('keydown-target-element');

      final eventContract =
          createEventContract(container: container, eventTypes: ['keydown']);
      final dispatchDelegate = DispatchDelegateSpy();
      createDispatcher(
        dispatchDelegate: dispatchDelegate,
        eventContract: eventContract,
        a11yClickSupport: true,
      );

      final keydownEvent = dispatchKeyboardEvent(targetElement, key: 'a').event;

      expectDispatched(
        dispatchDelegate,
        eventType: 'keydown',
        event: keydownEvent,
        targetElement: targetElement,
        actionName: 'handleKeydown',
        actionElement: actionElement,
      );
    });

    test('dispatches clickonly event', () {
      final container = getRequiredElementById('a11y-clickonly-container');
      final actionElement =
          getRequiredElementById('a11y-clickonly-action-element');
      final targetElement =
          getRequiredElementById('a11y-clickonly-target-element');

      final eventContract = createEventContract(
        container: container,
        eventTypes: ['click', 'keydown'],
      );
      final dispatchDelegate = DispatchDelegateSpy();
      createDispatcher(
        dispatchDelegate: dispatchDelegate,
        eventContract: eventContract,
        a11yClickSupport: true,
      );

      final clickEvent = dispatchMouseEvent(targetElement).event;

      expectDispatched(
        dispatchDelegate,
        eventType: 'clickonly',
        event: clickEvent,
        targetElement: targetElement,
        actionName: 'handleClickOnly',
        actionElement: actionElement,
      );
    });

    test('dispatches click event to click handler rather than clickonly', () {
      final container =
          getRequiredElementById('a11y-click-clickonly-container');
      final actionElement =
          getRequiredElementById('a11y-click-clickonly-action-element');
      final targetElement =
          getRequiredElementById('a11y-click-clickonly-target-element');

      final eventContract = createEventContract(
        container: container,
        eventTypes: ['click', 'keydown'],
      );
      final dispatchDelegate = DispatchDelegateSpy();
      createDispatcher(
        dispatchDelegate: dispatchDelegate,
        eventContract: eventContract,
        a11yClickSupport: true,
      );

      final clickEvent = dispatchMouseEvent(targetElement).event;

      expectDispatched(
        dispatchDelegate,
        eventType: 'click',
        event: clickEvent,
        targetElement: targetElement,
        actionName: 'handleClick',
        actionElement: actionElement,
      );
    });

    test('prevents default for enter key on anchor child', () {
      final container = getRequiredElementById('a11y-anchor-click-container');
      final actionElement =
          getRequiredElementById('a11y-anchor-click-action-element');
      final targetElement =
          getRequiredElementById('a11y-anchor-click-target-element');

      final eventContract = createEventContract(
        container: container,
        eventTypes: ['click', 'keydown'],
      );
      final dispatchDelegate = DispatchDelegateSpy();
      createDispatcher(
        dispatchDelegate: dispatchDelegate,
        eventContract: eventContract,
        a11yClickSupport: true,
      );

      final keydownEvent = dispatchKeyboardEvent(targetElement, key: 'Enter');

      expectDispatched(
        dispatchDelegate,
        eventType: 'click',
        event: keydownEvent.event,
        targetElement: targetElement,
        actionName: 'handleClick',
        actionElement: actionElement,
      );
      expect(keydownEvent.preventDefault.callCount, greaterThan(0));
    });
  });

  group('non-bubbling mouse events', () {
    setUp(() {
      EventContract.mouseSpecialSupport = true;
    });
    tearDown(() {
      EventContract.mouseSpecialSupport = false;
    });

    for (final (special, native, handlerName) in [
      ('mouseenter', 'mouseover', 'handleMouseEnter'),
      ('mouseleave', 'mouseout', 'handleMouseLeave'),
      ('pointerenter', 'pointerover', 'handlePointerEnter'),
      ('pointerleave', 'pointerout', 'handlePointerLeave'),
    ]) {
      test('dispatches matching $native as $special event', () {
        final container = getRequiredElementById('$special-container');
        final actionElement = getRequiredElementById('$special-action-element');
        final targetElement = getRequiredElementById('$special-target-element');

        final eventContract =
            createEventContract(container: container, eventTypes: [special]);
        final dispatchDelegate = DispatchDelegateSpy();
        createDispatcher(
          dispatchDelegate: dispatchDelegate,
          eventContract: eventContract,
          syntheticMouseEventSupport: true,
        );

        dispatchMouseEvent(
          targetElement,
          type: native,
          // Indicates that the mouse crossed the container boundary of the
          // target element.
          relatedTarget: container,
        );

        expect(dispatchDelegate.calls, hasLength(1));
        final eventInfoWrapper = dispatchDelegate.mostRecent;
        expect(eventInfoWrapper.getEventType(), special);
        final syntheticMouseEvent = eventInfoWrapper.getEvent();
        expect(syntheticMouseEvent.type, special);
        expect(syntheticMouseEvent.target, actionElement);
        expect(eventInfoWrapper.getTargetElement(), actionElement);
        expect(eventInfoWrapper.getAction()?.name, handlerName);
        expect(eventInfoWrapper.getAction()?.element, actionElement);
      });

      test('does not dispatch non-matching $native event as $special', () {
        final container = getRequiredElementById('$special-container');
        final actionElement = getRequiredElementById('$special-action-element');
        final targetElement = getRequiredElementById('$special-target-element');

        final eventContract =
            createEventContract(container: container, eventTypes: [special]);
        final dispatchDelegate = DispatchDelegateSpy();
        createDispatcher(
          dispatchDelegate: dispatchDelegate,
          eventContract: eventContract,
          syntheticMouseEventSupport: true,
        );

        dispatchMouseEvent(
          targetElement,
          type: native,
          // Indicates that the mouse moved between the action element and
          // the target element.
          relatedTarget: actionElement,
        );

        // For failed `$special` events, a global event is still dispatched
        // without an action.
        expect(dispatchDelegate.calls, hasLength(1));
        final eventInfoWrapper = dispatchDelegate.mostRecent;
        expect(eventInfoWrapper.getEventType(), special);
        final mouseEvent = eventInfoWrapper.getEvent();
        expect(mouseEvent.type, native);
        expect(mouseEvent.target, targetElement);
        expect(eventInfoWrapper.getTargetElement(), targetElement);
        expect(eventInfoWrapper.getAction(), isNull);
      });
    }
  });

  test('action map does not resolve Object.prototype properties as actions',
      () {
    final actionElement = getRequiredElementById('click-action-element');
    final targetElement = getRequiredElementById('click-target-element');
    final container = getRequiredElementById('click-container');

    actionElement.setAttribute('jsaction', 'click:handleClick');
    cache.clear(actionElement);

    final actionResolver = ActionResolver();
    final eventInfo = createEventInfo(
      eventType: 'toString',
      event: web.Event('toString'),
      targetElement: targetElement,
      container: container,
      timestamp: 0,
    );

    actionResolver.resolveAction(eventInfo);

    expect(EventInfoWrapper(eventInfo).getAction(), isNull);
  });
}
