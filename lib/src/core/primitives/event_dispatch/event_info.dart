// Port of angular/packages/core/primitives/event-dispatch/src/event_info.ts
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'event_info_properties.dart';

/// Records information about the action that should handle a given `Event`.
final class ActionInfo {
  const ActionInfo({required this.name, required this.element});

  final String name;

  final web.Element element;

  @override
  bool operator ==(Object other) =>
      other is ActionInfo && other.name == name && other.element == element;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'ActionInfo($name)';
}

/// Angular's `ActionInfoInternal` tuple: a JS array `[name, element]`.
extension type ActionInfoInternal._(JSArray<JSAny?> _)
    implements JSArray<JSAny?> {
  factory ActionInfoInternal(String name, web.Element element) =>
      ActionInfoInternal._(<JSAny?>[name.toJS, element].toJS);
}

/// Records information for later handling of events. This type is
/// shared, and instances of it are passed, between the eventcontract
/// and the dispatcher jsbinary (and the inline early event contract
/// script, see contract_binary.dart). Therefore, the fields of this type
/// are plain JS properties with stable names (see [EventInfoProperty]).
///
/// 'targetElement' is the element the action occurred on, 'actionElement'
/// is the element that has the jsaction handler.
///
/// A null 'actionElement' identifies an EventInfo instance that didn't match a
/// jsaction attribute.  This allows us to execute global event handlers with
/// the appropriate event type (including a11y clicks and custom events).
extension type EventInfo._(JSObject _) implements JSObject {
  @JS(EventInfoProperty.eventType)
  external String get eventType;
  @JS(EventInfoProperty.eventType)
  external set eventType(String value);

  @JS(EventInfoProperty.event)
  external web.Event get event;
  @JS(EventInfoProperty.event)
  external set event(web.Event value);

  @JS(EventInfoProperty.targetElement)
  external web.Element get targetElement;
  @JS(EventInfoProperty.targetElement)
  external set targetElement(web.Element value);

  /// The element that is the container for this Event.
  @JS(EventInfoProperty.container)
  external web.Element get eic;
  @JS(EventInfoProperty.container)
  external set eic(web.Element value);

  @JS(EventInfoProperty.timeStamp)
  external double get timeStamp;
  @JS(EventInfoProperty.timeStamp)
  external set timeStamp(double value);

  /// The action parsed from the JSAction element.
  @JS(EventInfoProperty.action)
  external ActionInfoInternal? get eia;
  @JS(EventInfoProperty.action)
  external set eia(ActionInfoInternal? value);

  /// Whether this `Event` is a replay event, meaning no dispatcher was
  /// installed when this `Event` was originally dispatched.
  @JS(EventInfoProperty.isReplay)
  external bool? get eirp;
  @JS(EventInfoProperty.isReplay)
  external set eirp(bool? value);

  /// Whether this `Event` represents a `keydown` event that should be
  /// processed as a `click`. Only used when a11y click events is on.
  @JS(EventInfoProperty.a11yClickKey)
  external bool? get eiack;
  @JS(EventInfoProperty.a11yClickKey)
  external set eiack(bool? value);

  /// Whether action resolution has already run on this `EventInfo`.
  @JS(EventInfoProperty.resolved)
  external bool? get eir;
  @JS(EventInfoProperty.resolved)
  external set eir(bool? value);
}

/// Added for readability when accessing stable property names.
String getEventType(EventInfo eventInfo) => eventInfo.eventType;

/// Added for readability when accessing stable property names.
void setEventType(EventInfo eventInfo, String eventType) {
  eventInfo.eventType = eventType;
}

/// Added for readability when accessing stable property names.
web.Event getEvent(EventInfo eventInfo) => eventInfo.event;

/// Added for readability when accessing stable property names.
void setEvent(EventInfo eventInfo, web.Event event) {
  eventInfo.event = event;
}

/// Added for readability when accessing stable property names.
web.Element getTargetElement(EventInfo eventInfo) => eventInfo.targetElement;

/// Added for readability when accessing stable property names.
void setTargetElement(EventInfo eventInfo, web.Element targetElement) {
  eventInfo.targetElement = targetElement;
}

/// Added for readability when accessing stable property names.
web.Element getContainer(EventInfo eventInfo) => eventInfo.eic;

/// Added for readability when accessing stable property names.
void setContainer(EventInfo eventInfo, web.Element container) {
  eventInfo.eic = container;
}

/// Added for readability when accessing stable property names.
double getTimestamp(EventInfo eventInfo) => eventInfo.timeStamp;

/// Added for readability when accessing stable property names.
void setTimestamp(EventInfo eventInfo, num timestamp) {
  eventInfo.timeStamp = timestamp.toDouble();
}

/// Added for readability when accessing stable property names.
ActionInfoInternal? getAction(EventInfo eventInfo) => eventInfo.eia;

/// Added for readability when accessing stable property names.
void setAction(
  EventInfo eventInfo,
  String actionName,
  web.Element actionElement,
) {
  eventInfo.eia = ActionInfoInternal(actionName, actionElement);
}

/// Added for readability when accessing stable property names.
void unsetAction(EventInfo eventInfo) {
  eventInfo.eia = null;
}

/// Added for readability when accessing stable property names.
String getActionName(ActionInfoInternal actionInfo) =>
    (actionInfo[0] as JSString).toDart;

/// Added for readability when accessing stable property names.
web.Element getActionElement(ActionInfoInternal actionInfo) =>
    actionInfo[1] as web.Element;

/// Added for readability when accessing stable property names.
bool? getIsReplay(EventInfo eventInfo) => eventInfo.eirp;

/// Added for readability when accessing stable property names.
void setIsReplay(EventInfo eventInfo, bool replay) {
  eventInfo.eirp = replay;
}

/// Added for readability when accessing stable property names.
bool? getA11yClickKey(EventInfo eventInfo) => eventInfo.eiack;

/// Added for readability when accessing stable property names.
void setA11yClickKey(EventInfo eventInfo, bool a11yClickKey) {
  eventInfo.eiack = a11yClickKey;
}

/// Added for readability when accessing stable property names.
bool? getResolved(EventInfo eventInfo) => eventInfo.eir;

/// Added for readability when accessing stable property names.
void setResolved(EventInfo eventInfo, bool resolved) {
  eventInfo.eir = resolved;
}

/// Clones an `EventInfo`.
EventInfo cloneEventInfo(EventInfo eventInfo) {
  final clone = EventInfo._(JSObject())
    ..eventType = eventInfo.eventType
    ..event = eventInfo.event
    ..targetElement = eventInfo.targetElement
    ..eic = eventInfo.eic
    ..eia = eventInfo.eia
    ..timeStamp = eventInfo.timeStamp
    ..eirp = eventInfo.eirp
    ..eiack = eventInfo.eiack
    ..eir = eventInfo.eir;
  return clone;
}

/// Utility function for creating an `EventInfo`.
///
/// This can be used from code-size sensitive compilation units, as taking
/// parameters vs. an `Object` literal reduces code size.
EventInfo createEventInfoFromParameters(
  String eventType,
  web.Event event,
  web.Element targetElement,
  web.Element container,
  num timestamp, [
  ActionInfoInternal? action,
  bool? isReplay,
  bool? a11yClickKey,
]) {
  return EventInfo._(JSObject())
    ..eventType = eventType
    ..event = event
    ..targetElement = targetElement
    ..eic = container
    ..timeStamp = timestamp.toDouble()
    ..eia = action
    ..eirp = isReplay
    ..eiack = a11yClickKey;
}

/// Utility function for creating an `EventInfo`.
///
/// This should be used in compilation units that are less sensitive to code
/// size.
EventInfo createEventInfo({
  required String eventType,
  required web.Event event,
  required web.Element targetElement,
  required web.Element container,
  required num timestamp,
  ActionInfo? action,
  bool? isReplay,
  bool? a11yClickKey,
}) {
  return EventInfo._(JSObject())
    ..eventType = eventType
    ..event = event
    ..targetElement = targetElement
    ..eic = container
    ..timeStamp = timestamp.toDouble()
    ..eia =
        action != null ? ActionInfoInternal(action.name, action.element) : null
    ..eirp = isReplay
    ..eiack = a11yClickKey;
}

/// Utility class around an `EventInfo`.
///
/// This should be used in compilation units that are less sensitive to code
/// size. (The methods read the stable properties directly: inside the class
/// body the method names shadow the top-level accessors they mirror.)
final class EventInfoWrapper {
  EventInfoWrapper(this.eventInfo);

  final EventInfo eventInfo;

  String getEventType() => eventInfo.eventType;

  void setEventType(String eventType) {
    eventInfo.eventType = eventType;
  }

  web.Event getEvent() => eventInfo.event;

  void setEvent(web.Event event) {
    eventInfo.event = event;
  }

  web.Element getTargetElement() => eventInfo.targetElement;

  void setTargetElement(web.Element targetElement) {
    eventInfo.targetElement = targetElement;
  }

  web.Element getContainer() => eventInfo.eic;

  void setContainer(web.Element container) {
    eventInfo.eic = container;
  }

  double getTimestamp() => eventInfo.timeStamp;

  void setTimestamp(num timestamp) {
    eventInfo.timeStamp = timestamp.toDouble();
  }

  ActionInfo? getAction() {
    final action = eventInfo.eia;
    if (action == null) return null;
    return ActionInfo(
      name: getActionName(action),
      element: getActionElement(action),
    );
  }

  void setAction(ActionInfo? action) {
    if (action == null) {
      unsetAction(eventInfo);
      return;
    }
    eventInfo.eia = ActionInfoInternal(action.name, action.element);
  }

  bool? getIsReplay() => eventInfo.eirp;

  void setIsReplay(bool replay) {
    eventInfo.eirp = replay;
  }

  bool? getResolved() => eventInfo.eir;

  void setResolved(bool resolved) {
    eventInfo.eir = resolved;
  }

  EventInfoWrapper clone() => EventInfoWrapper(cloneEventInfo(eventInfo));
}
