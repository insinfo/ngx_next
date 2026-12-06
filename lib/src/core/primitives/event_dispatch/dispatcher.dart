// Port of angular/packages/core/primitives/event-dispatch/src/dispatcher.ts
import 'dart:async';

import 'package:web/web.dart' as web;

import 'action_resolver.dart';
import 'event.dart' as event_lib;
import 'event_info.dart';
import 'event_type.dart';
import 'eventcontract.dart' show UnrenamedEventContract;
import 'restriction.dart';

/// A replayer is a function that is called when there are queued events,
/// either from the `EventContract` or when there are no detected handlers.
typedef Replayer = void Function(List<EventInfoWrapper> eventInfoWrappers);

/// Receives a DOM event, determines the jsaction associated with the source
/// element of the DOM event, and invokes the handler associated with the
/// jsaction.
class Dispatcher {
  /// Options are:
  ///   - [eventReplayer]: When the event contract dispatches replay events
  ///      to the Dispatcher, the Dispatcher collects them and in the next tick
  ///      dispatches them to the `eventReplayer`. Defaults to dispatching to
  ///      [_dispatchDelegate].
  ///
  /// The dispatch delegate is a function that should handle dispatching an
  /// `EventInfoWrapper` to handlers.
  Dispatcher(
    this._dispatchDelegate, {
    ActionResolver? actionResolver,
    Replayer? eventReplayer,
  })  : _actionResolver = actionResolver,
        _eventReplayer = eventReplayer;

  final void Function(EventInfoWrapper eventInfoWrapper) _dispatchDelegate;

  /// The ActionResolver to use to resolve actions.
  final ActionResolver? _actionResolver;

  /// The replayer function to be called when there are queued events.
  final Replayer? _eventReplayer;

  /// Whether the event replay is scheduled.
  bool _eventReplayScheduled = false;

  /// The queue of events.
  final List<EventInfoWrapper> _replayEventInfoWrappers = <EventInfoWrapper>[];

  /// Receives an event or the event queue from the EventContract. The event
  /// queue is copied and it attempts to replay.
  /// If event info is passed in it looks for an action handler that can
  /// handle the given event.  If there is no handler registered queues the
  /// event and checks if a loader is registered for the given namespace. If
  /// so, calls it.
  ///
  /// Alternatively, if in global dispatch mode, calls all registered global
  /// handlers for the appropriate event type.
  ///
  /// The three functionalities of this call are deliberately not split into
  /// three methods (and then declared as an abstract interface), because the
  /// interface is used by EventContract, which lives in a different jsbinary.
  /// Therefore the interface between the three is defined entirely in terms
  /// that are invariant under jscompiler processing (Function and Array, as
  /// opposed to a custom type with method names).
  void dispatch(EventInfo eventInfo) {
    final eventInfoWrapper = EventInfoWrapper(eventInfo);
    _actionResolver?.resolveEventType(eventInfo);
    _actionResolver?.resolveAction(eventInfo);
    final action = eventInfoWrapper.getAction();
    if (action != null &&
        _shouldPreventDefaultBeforeDispatching(
          action.element,
          eventInfoWrapper,
        )) {
      event_lib.preventDefault(eventInfoWrapper.getEvent());
    }
    if (_eventReplayer != null && eventInfoWrapper.getIsReplay() == true) {
      _scheduleEventInfoWrapperReplay(eventInfoWrapper);
      return;
    }
    _dispatchDelegate(eventInfoWrapper);
  }

  /// Schedules an `EventInfoWrapper` for replay. The replaying will happen in
  /// its own stack once the current flow cedes control. This is done to mimic
  /// browser event handling.
  void _scheduleEventInfoWrapperReplay(EventInfoWrapper eventInfoWrapper) {
    _replayEventInfoWrappers.add(eventInfoWrapper);
    if (_eventReplayScheduled) {
      return;
    }
    _eventReplayScheduled = true;
    // Angular: `Promise.resolve().then(...)`. As in Angular, the replayer
    // receives the (never cleared) queue itself.
    scheduleMicrotask(() {
      _eventReplayScheduled = false;
      _eventReplayer!(_replayEventInfoWrappers);
    });
  }
}

/// Creates an `EventReplayer` that calls the `replay` function for every
/// `eventInfoWrapper` in the queue.
Replayer createEventReplayer(
  void Function(EventInfoWrapper eventInfoWrapper) replay,
) {
  return (List<EventInfoWrapper> eventInfoWrappers) {
    for (final eventInfoWrapper in eventInfoWrappers) {
      replay(eventInfoWrapper);
    }
  };
}

/// Returns true if the default action of this event should be prevented
/// before this event is dispatched.
bool _shouldPreventDefaultBeforeDispatching(
  web.Element actionElement,
  EventInfoWrapper eventInfoWrapper,
) {
  // Prevent browser from following <a> node links if a jsaction is present
  // and we are dispatching the action now. Note that the targetElement may be
  // a child of an anchor that has a jsaction attached. For that reason, we
  // need to check the actionElement rather than the targetElement.
  return actionElement.tagName == 'A' &&
      (eventInfoWrapper.getEventType() == EventType.click ||
          eventInfoWrapper.getEventType() == EventType.clickmod);
}

/// Registers deferred functionality for an EventContract and a Jsaction
/// Dispatcher.
void registerDispatcher(
  UnrenamedEventContract eventContract,
  Dispatcher dispatcher,
) {
  eventContract.ecrd((EventInfo eventInfo) {
    dispatcher.dispatch(eventInfo);
  }, Restriction.iAmTheJsactionFramework);
}
