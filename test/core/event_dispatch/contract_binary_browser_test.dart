// Browser tests for the inline early event contract script
// (contract_binary.dart) and the app-scoped bootstrap
// (bootstrap_app_scoped.dart), wired like Angular's `initEventReplay`
// (angular/packages/core/src/hydration/event_replay.ts).
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/src/core/primitives/event_dispatch/event_dispatch.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'browser_test_utils.dart';

const String domContent = '''
<div id="app">
  <div id="action-element" jsaction="click:handleClick">
    <div id="target-element"></div>
  </div>
  <button id="focus-element" jsaction="focus:handleFocus">Focus</button>
</div>
''';

const String appId = 'ng-test';

/// Installs the contract like the server does: inline script, then the
/// bootstrap call.
void runContractScript(
    web.Element container, List<String> bubble, List<String> capture) {
  final script = web.document.createElement('script') as web.HTMLScriptElement
    ..id = eventDispatchScriptId
    ..text = eventDispatchContractScript;
  web.document.head!.append(script);
  addTearDown(() => script.remove());
  globalContext.callMethod<JSAny?>(
    EarlyJsactionGlobal.bootstrapFunction.toJS,
    container,
    appId.toJS,
    [for (final t in bubble) t.toJS].toJS,
    [for (final t in capture) t.toJS].toJS,
  );
}

List<String> objectKeys(JSObject object) => [
      for (final key in (globalContext['Object'] as JSObject)
          .callMethod<JSArray<JSString>>('keys'.toJS, object)
          .toDart)
        key.toDart,
    ];

void main() {
  setUp(() {
    setBodyHtml(domContent);
    addTearDown(() {
      clearAppScopedEarlyEventContract(appId);
      globalContext.delete(EarlyJsactionGlobal.appScopedData.toJS);
      globalContext.delete(EarlyJsactionGlobal.bootstrapFunction.toJS);
    });
  });

  test('the script defines window.__jsaction_bootstrap and window._ejsas', () {
    final app = getRequiredElementById('app');
    runContractScript(app, ['click'], ['focus']);

    expect(
      globalContext[EarlyJsactionGlobal.bootstrapFunction]
          .typeofEquals('function'),
      isTrue,
    );
    final data = EarlyJsactionDataContainer.window().appScoped(appId);
    expect(data, isNotNull);
    expect(objectKeys(data!), EarlyJsactionDataProperty.all);
    expect(data.c, app);
    expect(data.eventTypes, ['click']);
    expect(data.captureEventTypes, ['focus']);
    expect(data.q.length, 0);
  });

  test('the script queues EventInfos with Angular property names', () {
    final app = getRequiredElementById('app');
    final target = getRequiredElementById('target-element');
    runContractScript(app, ['click'], ['focus']);

    final clickEvent = dispatchMouseEvent(target).event;

    final queued = getAppScopedQueuedEventInfos(appId);
    expect(queued, hasLength(1));
    final eventInfo = queued.single;
    expect(objectKeys(eventInfo), EventInfoProperty.fromParameters);
    expect(eventInfo.eventType, 'click');
    expect(eventInfo.event, clickEvent);
    expect(eventInfo.targetElement, target);
    expect(eventInfo.eic, app);
    expect(eventInfo.timeStamp, greaterThan(0));
    expect(eventInfo.eia, isNull);
    expect(eventInfo.eirp, isNull);
    expect(eventInfo.eiack, isNull);
  });

  test('the Dart bootstrap creates the same shape as the script', () {
    final app = getRequiredElementById('app');
    final target = getRequiredElementById('target-element');
    final sink = EarlyJsactionDataContainer(JSObject());
    bootstrapAppScopedEarlyEventContract(
        app, appId, ['click'], ['focus'], sink);

    dispatchMouseEvent(target);

    final data = sink.appScoped(appId)!;
    expect(objectKeys(data), EarlyJsactionDataProperty.all);
    expect(data.eventTypes, ['click']);
    expect(data.captureEventTypes, ['focus']);
    final queued = getAppScopedQueuedEventInfos(appId, sink);
    expect(queued, hasLength(1));
    expect(objectKeys(queued.single), EventInfoProperty.fromParameters);

    clearAppScopedEarlyEventContract(appId, sink);
    expect(sink.appScoped(appId), isNull);
    dispatchMouseEvent(target);
    expect(data.q.length, 1);
  });

  test('registerAppScopedDispatcher and removeAllAppScopedEventListeners', () {
    final app = getRequiredElementById('app');
    runContractScript(app, ['click'], []);
    final data = EarlyJsactionDataContainer.window().appScoped(appId)!;
    final initialDispatcher = data.d;

    final received = <EventInfo>[];
    registerAppScopedDispatcher(appId, received.add);
    // (Not `isNot(initialDispatcher)`: package:matcher would treat the JS
    // function as a predicate and call it, queueing a bogus entry.)
    expect(identical(data.d, initialDispatcher), isFalse);

    // As in Angular, the early handler keeps queueing through the initial
    // dispatcher it closed over.
    dispatchMouseEvent(getRequiredElementById('target-element'));
    expect(data.q.length, 1);
    expect(received, isEmpty);

    removeAllAppScopedEventListeners(appId);
    dispatchMouseEvent(getRequiredElementById('target-element'));
    expect(data.q.length, 1);
  });

  test('replays early events like initEventReplay', () {
    final app = getRequiredElementById('app');
    final actionElement = getRequiredElementById('action-element');
    final target = getRequiredElementById('target-element');
    final focusElement = getRequiredElementById('focus-element');
    runContractScript(app, ['click'], ['focus']);

    final clickEvent = dispatchMouseEvent(target).event;
    focusElement.focus();
    final hadFocus = getAppScopedQueuedEventInfos(appId).length == 2;

    // angular/packages/core/src/hydration/event_replay.ts: initEventReplay.
    final earlyJsactionData =
        EarlyJsactionDataContainer.window().appScoped(appId)!;
    final eventContract =
        EventContract(EventContractContainer(earlyJsactionData.c));
    for (final et in earlyJsactionData.eventTypes) {
      eventContract.addEvent(et);
    }
    for (final et in earlyJsactionData.captureEventTypes) {
      eventContract.addEvent(et);
    }
    final eventInfos = getAppScopedQueuedEventInfos(appId);
    eventContract.replayEarlyEventInfos(eventInfos);
    clearAppScopedEarlyEventContract(appId);
    expect(EarlyJsactionDataContainer.window().appScoped(appId), isNull);

    final dispatched = <(String, web.EventTarget?, int, web.EventTarget?)>[];
    final dispatcher = EventDispatcher((event, actionName) {
      dispatched.add(
        (actionName, event.currentTarget, event.eventPhase, event.target),
      );
    });
    registerDispatcher(eventContract, dispatcher);

    expect(dispatched.first, (
      'handleClick',
      actionElement,
      EventPhase.replay,
      target,
    ));
    if (hadFocus) {
      expect(dispatched, hasLength(2));
      expect(dispatched[1], (
        'handleFocus',
        focusElement,
        EventPhase.replay,
        focusElement,
      ));
    } else {
      expect(dispatched, hasLength(1));
    }
    expect(clickEvent.eventPhase, EventPhase.replay);

    // Live events now go through the late contract, not the early queue.
    dispatched.clear();
    final liveClick = dispatchMouseEvent(target).event;
    expect(dispatched, hasLength(1));
    expect(dispatched.single.$1, 'handleClick');
    expect(dispatched.single.$2, actionElement);
    expect(liveClick.eventPhase, isNot(EventPhase.replay));
    expect(eventInfos, hasLength(hadFocus ? 2 : 1));

    eventContract.cleanUp();
  });

  test('getActionCache stores the parsed map on the element', () {
    final element = getRequiredElementById('action-element');
    final actionMap = getActionCache(element);
    actionMap['click'] = 'custom';
    expect(getActionCache(element)['click'], 'custom');
    expect(
      element.getProperty<JSAny?>(Property.jsaction.toJS),
      actionMap,
    );
  });
}
