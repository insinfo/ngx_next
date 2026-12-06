// Port of angular/packages/core/primitives/event-dispatch/src/eventcontract.ts
//
// Implements the local event handling contract. This allows DOM objects in a
// container that enters into this contract to define event handlers which
// are executed in a local context.
//
// One EventContract instance can manage the contract for multiple
// containers, which are added using the addContainer() method.
//
// Events can be registered using the addEvent() method.
//
// A Dispatcher is added using the registerDispatcher() method. Until there is
// a dispatcher, events are queued. The idea is that the EventContract
// class is inlined in the HTML of the top level page and instantiated
// right after the start of <body>. The Dispatcher class is contained
// in the external deferred js, and instantiated and registered with
// EventContract when the external javascript in the page loads. The
// external javascript will also register the jsaction handlers, which
// then pick up the queued events at the time of registration.
//
// Since this class is meant to be inlined in the main page HTML, the
// size of the binary compiled from this file MUST be kept as small as
// possible and thus its dependencies to a minimum.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'earlyeventcontract.dart';
import 'event.dart' as event_lib;
import 'event_contract_container.dart';
import 'event_contract_defines.dart' as defines;
import 'event_info.dart' as event_info_lib;
import 'event_info_properties.dart';
import 'event_type.dart';
import 'js_util.dart';
import 'restriction.dart';

/// The API of an EventContract that is safe to call from any compilation
/// unit.
abstract interface class UnrenamedEventContract {
  /// Alias for Jsaction EventContract registerDispatcher.
  void ecrd(EventContractDispatcher dispatcher, Restriction restriction);
}

/// A function that is called to handle events captured by the EventContract.
///
/// Angular: `Dispatcher` in eventcontract.ts (renamed in Dart because
/// dispatcher.dart defines the `Dispatcher` class). Angular's type also has an
/// optional `globalDispatch` parameter that `EventContract` never passes; it
/// is omitted so that plain `(eventInfo) {...}` closures are accepted.
typedef EventContractDispatcher = void Function(
  event_info_lib.EventInfo eventInfo,
);

/// A function that handles an event dispatched from the browser.
///
/// eventType: May differ from `event.type` if JSAction uses a
/// short-hand name or is patching over an non-bubbling event with a bubbling
/// variant.
/// event: The native browser event.
/// container: The container for this dispatch.
typedef EventHandler = void Function(
  String eventType,
  web.Event event,
  web.Element container,
);

/// EventContract intercepts events in the bubbling phase at the
/// boundary of a container element, and maps them to generic actions
/// which are specified using the custom jsaction attribute in
/// HTML. Behavior of the application is then specified in terms of
/// handler for such actions, cf. jsaction.Dispatcher in dispatcher.js.
///
/// This has several benefits: (1) No DOM event handlers need to be
/// registered on the specific elements in the UI. (2) The set of
/// events that the application has to handle can be specified in terms
/// of the semantics of the application, rather than in terms of DOM
/// events. (3) Invocation of handlers can be delayed and handlers can
/// be delay loaded in a generic way.
class EventContract implements UnrenamedEventContract {
  EventContract(EventContractContainerManager containerManager)
      : _containerManager = containerManager;

  /// Angular: `EventContract.MOUSE_SPECIAL_SUPPORT`.
  static bool mouseSpecialSupport = defines.mouseSpecialSupport;

  EventContractContainerManager? _containerManager;

  /// The DOM events which this contract covers. Used to prevent double
  /// registration of event types. The value of the map is the
  /// internally created DOM event handler function that handles the
  /// DOM events. See addEvent().
  Map<String, EventHandler> _eventHandlers = <String, EventHandler>{};

  Map<String, List<String>> _browserEventTypeToExtraEventTypes =
      <String, List<String>>{};

  /// The dispatcher function. Events are passed to this function for
  /// handling once it was set using the registerDispatcher() method. This is
  /// done because the function is passed from another jsbinary, so passing
  /// the instance and invoking the method here would require to leave the
  /// method unobfuscated.
  EventContractDispatcher? _dispatcher;

  /// The list of suspended `EventInfo` that will be dispatched
  /// as soon as the `Dispatcher` is registered.
  List<event_info_lib.EventInfo>? _queuedEventInfos =
      <event_info_lib.EventInfo>[];

  void _handleEvent(String eventType, web.Event event, web.Element container) {
    final eventInfo = event_info_lib.createEventInfoFromParameters(
      /* eventType= */ eventType,
      /* event= */ event,
      /* targetElement= */ event.target as web.Element,
      /* container= */ container,
      /* timestamp= */ dateNow(),
    );
    _handleEventInfo(eventInfo);
  }

  /// Handle an `EventInfo`.
  void _handleEventInfo(event_info_lib.EventInfo eventInfo) {
    final dispatcher = _dispatcher;
    if (dispatcher == null) {
      // All events are queued when the dispatcher isn't yet loaded.
      event_info_lib.setIsReplay(eventInfo, true);
      _queuedEventInfos?.add(eventInfo);
      return;
    }
    dispatcher(eventInfo);
  }

  /// Enables jsaction handlers to be called for the event type given by
  /// name.
  ///
  /// If the event is already registered, this does nothing.
  ///
  /// [prefixedEventType]: If supplied, this event is used in the actual
  /// browser event registration instead of the name that is exposed to
  /// jsaction. Use this if you e.g. want users to be able to subscribe to
  /// jsaction="transitionEnd:foo" while the underlying event is
  /// webkitTransitionEnd in one browser and mozTransitionEnd in another.
  /// (As in Angular, an empty string means "not supplied".)
  ///
  /// [passive]: A boolean value that, if `true`, indicates that the event
  /// handler will never call `preventDefault()`.
  void addEvent(String eventType, [String? prefixedEventType, bool? passive]) {
    final containerManager = _containerManager;
    if (_eventHandlers.containsKey(eventType) || containerManager == null) {
      return;
    }

    if (!EventContract.mouseSpecialSupport &&
        mouseSpecialEventTypes.contains(eventType)) {
      return;
    }

    void eventHandler(
      String eventType,
      web.Event event,
      web.Element container,
    ) {
      _handleEvent(eventType, event, container);
    }

    // Store the callback to allow us to replay events.
    _eventHandlers[eventType] = eventHandler;

    final browserEventType = event_lib.getBrowserEventType(
      prefixedEventType == null || prefixedEventType.isEmpty
          ? eventType
          : prefixedEventType,
    );

    if (browserEventType != eventType) {
      final eventTypes =
          _browserEventTypeToExtraEventTypes[browserEventType] ?? <String>[];
      eventTypes.add(eventType);
      _browserEventTypeToExtraEventTypes[browserEventType] = eventTypes;
    }

    containerManager.addEventListener(
      browserEventType,
      (web.Element element) {
        return (web.Event event) {
          eventHandler(eventType, event, element);
        };
      },
      passive,
    );
  }

  /// Gets the queued early events and replay them using the appropriate
  /// handler in the provided event contract. Once all the events are
  /// replayed, it cleans up the early contract.
  ///
  /// [earlyJsactionData] defaults to `window._ejsa`.
  void replayEarlyEvents([EarlyJsactionData? earlyJsactionData]) {
    earlyJsactionData ??= EarlyJsactionDataContainer.window().ejsa;
    // Check if the early contract is present and prevent calling this function
    // more than once.
    if (earlyJsactionData == null) {
      return;
    }

    // Replay the early contract events.
    replayEarlyEventInfos(earlyJsactionData.q.toDart);

    // Clean up the early contract.
    removeAllEventListeners(earlyJsactionData);
    globalContext.delete(EarlyJsactionGlobal.globalData.toJS);
  }

  /// Replays all the early `EventInfo` objects, dispatching them through the
  /// normal `EventContract` flow.
  void replayEarlyEventInfos(List<event_info_lib.EventInfo> earlyEventInfos) {
    for (var i = 0; i < earlyEventInfos.length; i++) {
      final earlyEventInfo = earlyEventInfos[i];
      final eventTypes =
          _getEventTypesForBrowserEventType(earlyEventInfo.eventType);
      for (var j = 0; j < eventTypes.length; j++) {
        final eventInfo = event_info_lib.cloneEventInfo(earlyEventInfo);
        // EventInfo eventType maps to JSAction's internal event type,
        // rather than the browser event type.
        event_info_lib.setEventType(eventInfo, eventTypes[j]);
        _handleEventInfo(eventInfo);
      }
    }
  }

  /// Returns all JSAction event types that have been registered for a given
  /// browser event type.
  List<String> _getEventTypesForBrowserEventType(String browserEventType) {
    final eventTypes = <String>[];
    if (_eventHandlers[browserEventType] != null) {
      eventTypes.add(browserEventType);
    }
    final extraEventTypes =
        _browserEventTypeToExtraEventTypes[browserEventType];
    if (extraEventTypes != null) {
      eventTypes.addAll(extraEventTypes);
    }
    return eventTypes;
  }

  /// Returns the event handler function for a given event type.
  EventHandler? handler(String eventType) => _eventHandlers[eventType];

  /// Cleans up the event contract. This resets all of the `EventContract`'s
  /// internal state. Users are responsible for not using this `EventContract`
  /// after it has been cleaned up.
  void cleanUp() {
    _containerManager?.cleanUp();
    _containerManager = null;
    _eventHandlers = <String, EventHandler>{};
    _browserEventTypeToExtraEventTypes = <String, List<String>>{};
    _dispatcher = null;
    _queuedEventInfos = <event_info_lib.EventInfo>[];
  }

  /// Register a dispatcher function. Event info of each event mapped to
  /// a jsaction is passed for handling to this callback. The queued
  /// events are passed as well to the dispatcher for later replaying
  /// once the dispatcher is registered. Clears the event queue to null.
  void registerDispatcher(
    EventContractDispatcher dispatcher,
    Restriction restriction,
  ) {
    ecrd(dispatcher, restriction);
  }

  /// Unrenamed alias for registerDispatcher. Necessary for any codebases that
  /// split the `EventContract` and `Dispatcher` code into different
  /// compilation units.
  @override
  void ecrd(EventContractDispatcher dispatcher, Restriction restriction) {
    _dispatcher = dispatcher;

    final queuedEventInfos = _queuedEventInfos;
    if (queuedEventInfos != null && queuedEventInfos.isNotEmpty) {
      for (var i = 0; i < queuedEventInfos.length; i++) {
        _handleEventInfo(queuedEventInfos[i]);
      }
      _queuedEventInfos = null;
    }
  }
}
