// Port of angular/packages/core/primitives/event-dispatch/src/event_dispatcher.ts
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'action_resolver.dart';
import 'dispatcher.dart' show Dispatcher;
import 'event_info.dart';
import 'event_type.dart';
import 'eventcontract.dart' show UnrenamedEventContract;
import 'js_util.dart';
import 'restriction.dart';

/// Whether dev-mode error details are included (Angular: `ngDevMode`).
const bool _ngDevMode = !bool.fromEnvironment('ngx.prod');

/// A replayer is a function that is called when there are queued events, from
/// the `EventContract`.
///
/// Angular: `Replayer` in event_dispatcher.ts (renamed because dispatcher.dart
/// already defines a `Replayer` for `EventInfoWrapper`s; unused by Angular).
typedef EventDispatcherReplayer = void Function(List<web.Event> events);

/// The function [EventDispatcher] dispatches to: the (patched) browser event
/// and the name of the jsaction it was mapped to.
typedef EventDispatchDelegate = void Function(
  web.Event event,
  String actionName,
);

/// An internal symbol used to indicate whether propagation should be stopped
/// or not (Angular: `PROPAGATION_STOPPED_SYMBOL`,
/// `Symbol.for('propagationStopped')`).
final JSAny propagationStoppedSymbol = symbolFor('propagationStopped');

/// Extra event phases beyond what the browser provides.
abstract final class EventPhase {
  /// Angular: `EventPhase.REPLAY`. Compare with `event.eventPhase`.
  static const int replay = 101;
}

const String _preventDefaultErrorMessageDetails =
    ' Because event replay occurs after browser dispatch, `preventDefault` '
    'would have no effect. You can check whether an event is being replayed '
    'by accessing the event phase: '
    '`event.eventPhase === EventPhase.REPLAY`.';
const String _preventDefaultErrorMessage =
    '`preventDefault` called during event replay.';
const String _composedPathErrorMessageDetails =
    ' Because event replay occurs after browser '
    'dispatch, `composedPath()` will be empty. Iterate parent nodes from '
    '`event.target` or `event.currentTarget` if you need to check elements in '
    'the event path.';
const String _composedPathErrorMessage =
    '`composedPath` called during event replay.';

/// A dispatcher that uses browser-based `Event` semantics, for example
/// bubbling, `stopPropagation`, `currentTarget`, etc.
class EventDispatcher {
  /// Angular: `new EventDispatcher(dispatchDelegate, clickModSupport = true)`.
  ///
  /// The delegate receives the patched `web.Event` (with `currentTarget`, and
  /// for replays `target`/`eventPhase` set) and the action name; Angular
  /// callers that ignore the action name are written `(event, _) {...}`.
  EventDispatcher(this._dispatchDelegate, [bool clickModSupport = true])
      : _actionResolver = ActionResolver(clickModSupport: clickModSupport) {
    _dispatcher = Dispatcher(
      (EventInfoWrapper eventInfoWrapper) {
        _dispatchToDelegate(eventInfoWrapper);
      },
      actionResolver: _actionResolver,
    );
  }

  final EventDispatchDelegate _dispatchDelegate;

  final ActionResolver _actionResolver;

  late final Dispatcher _dispatcher;

  /// The entrypoint for the `EventContract` dispatch.
  void dispatch(EventInfo eventInfo) {
    _dispatcher.dispatch(eventInfo);
  }

  /// Internal method that does basic disaptching.
  void _dispatchToDelegate(EventInfoWrapper eventInfoWrapper) {
    if (eventInfoWrapper.getIsReplay() == true) {
      _prepareEventForReplay(eventInfoWrapper);
    }
    _prepareEventForBubbling(eventInfoWrapper);
    while (eventInfoWrapper.getAction() != null) {
      _prepareEventForDispatch(eventInfoWrapper);
      // If this is a capture event, ONLY dispatch if the action element is
      // the target.
      if (isCaptureEventType(eventInfoWrapper.getEventType()) &&
          eventInfoWrapper.getAction()!.element !=
              eventInfoWrapper.getTargetElement()) {
        return;
      }
      _dispatchDelegate(
        eventInfoWrapper.getEvent(),
        eventInfoWrapper.getAction()!.name,
      );
      if (_propagationStopped(eventInfoWrapper)) {
        return;
      }
      _actionResolver.resolveParentAction(eventInfoWrapper.eventInfo);
    }
  }
}

void _prepareEventForBubbling(EventInfoWrapper eventInfoWrapper) {
  final event = eventInfoWrapper.getEvent();
  final originalStopPropagation =
      readProperty(event, 'stopPropagation') as JSFunction;
  final stopPropagation = (() {
    event.setProperty(propagationStoppedSymbol, true.toJS);
    originalStopPropagation.callAsFunction(event);
  }).toJS;
  _patchEventInstance(event, 'stopPropagation', stopPropagation);
  _patchEventInstance(event, 'stopImmediatePropagation', stopPropagation);
}

bool _propagationStopped(EventInfoWrapper eventInfoWrapper) {
  final event = eventInfoWrapper.getEvent();
  return isTruthy(event.getProperty<JSAny?>(propagationStoppedSymbol));
}

void _prepareEventForReplay(EventInfoWrapper eventInfoWrapper) {
  final event = eventInfoWrapper.getEvent();
  final target = eventInfoWrapper.getTargetElement();
  final originalPreventDefault =
      readProperty(event, 'preventDefault') as JSFunction;
  _patchEventInstance(event, 'target', target);
  _patchEventInstance(event, 'eventPhase', EventPhase.replay.toJS);
  // Explicit `void` return types: closures that always throw would otherwise
  // be inferred as returning `Never`, which `toJS` rejects.
  void preventDefault() {
    originalPreventDefault.callAsFunction(event);
    throw StateError(
      _preventDefaultErrorMessage +
          (_ngDevMode ? _preventDefaultErrorMessageDetails : ''),
    );
  }

  void composedPath() {
    throw StateError(
      _composedPathErrorMessage +
          (_ngDevMode ? _composedPathErrorMessageDetails : ''),
    );
  }

  _patchEventInstance(event, 'preventDefault', preventDefault.toJS);
  _patchEventInstance(event, 'composedPath', composedPath.toJS);
}

void _prepareEventForDispatch(EventInfoWrapper eventInfoWrapper) {
  final event = eventInfoWrapper.getEvent();
  final currentTarget = eventInfoWrapper.getAction()?.element;
  if (currentTarget != null) {
    _patchEventInstance(
      event,
      'currentTarget',
      currentTarget,
      // `currentTarget` is going to get reassigned every dispatch.
      configurable: true,
    );
  }
}

/// Patch `Event` instance during non-standard `Event` dispatch. This patches
/// just the `Event` instance that the browser created, it does not patch
/// global properties or methods.
///
/// This is necessary because dispatching an `Event` outside of browser
/// dispatch results in incorrect properties and methods that need to be
/// polyfilled or do not work.
///
/// JSAction dispatch adds two extra "phases" to event dispatch:
/// 1. Event delegation - the event is being dispatched by a delegating event
///    handler on a container (typically `window.document.documentElement`), to
///    a delegated event handler on some child element. Certain `Event`
///    properties will be unintuitive, such as `currentTarget`, which would be
///    the container rather than the child element. Bubbling would also not
///    work. In order to emulate the browser, these properties and methods on
///    the `Event` are patched.
/// 2. Event replay - the event is being dispatched by the framework once the
///    handlers have been loaded (during hydration, or late-loaded). Certain
///    `Event` properties can be unset by the browser because the `Event` is no
///    longer actively being dispatched, such as `target`. Other methods have
///    no effect because the `Event` has already been dispatched, such as
///    `preventDefault`. Bubbling would also not work. These properties and
///    methods are patched, either to fill in information that the browser may
///    have removed, or to throw errors in methods that no longer behave as
///    expected.
void _patchEventInstance(
  web.Event event,
  String property,
  JSAny? value, {
  bool configurable = false,
}) {
  defineValueProperty(event, property, value, configurable: configurable);
}

/// Registers deferred functionality for an EventContract and a Jsaction
/// Dispatcher.
void registerDispatcher(
  UnrenamedEventContract eventContract,
  EventDispatcher dispatcher,
) {
  eventContract.ecrd((EventInfo eventInfo) {
    dispatcher.dispatch(eventInfo);
  }, Restriction.iAmTheJsactionFramework);
}
