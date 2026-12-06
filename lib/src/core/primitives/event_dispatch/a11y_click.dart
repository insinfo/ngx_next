// Port of angular/packages/core/primitives/event-dispatch/src/a11y_click.ts
import 'package:web/web.dart' as web;

import 'cache.dart' show ActionMap;
import 'event.dart' as event_lib;
import 'event_info.dart' as event_info_lib;
import 'event_type.dart';

/// Update `EventInfo` to be `eventType = 'click'` and sets `a11yClickKey` if
/// it is a a11y click.
void updateEventInfoForA11yClick(event_info_lib.EventInfo eventInfo) {
  if (!event_lib.isActionKeyEvent(event_info_lib.getEvent(eventInfo))) {
    return;
  }
  event_info_lib.setA11yClickKey(eventInfo, true);
  // A 'click' triggered by a DOM keypress should be mapped to the 'click'
  // jsaction.
  event_info_lib.setEventType(eventInfo, EventType.click);
}

/// Call `preventDefault` on an a11y click if it is space key or to prevent
/// the browser's default action for native HTML controls.
void preventDefaultForA11yClick(event_info_lib.EventInfo eventInfo) {
  if (event_info_lib.getA11yClickKey(eventInfo) != true ||
      (!event_lib.isSpaceKeyEvent(event_info_lib.getEvent(eventInfo)) &&
          !event_lib.shouldCallPreventDefaultOnNativeHtmlControl(
            event_info_lib.getEvent(eventInfo),
          ))) {
    return;
  }
  event_lib.preventDefault(event_info_lib.getEvent(eventInfo));
}

/// Sets the `action` to `clickonly` for a click event that is not an a11y
/// click and if there is not already a click action.
void populateClickOnlyAction(
  web.Element actionElement,
  event_info_lib.EventInfo eventInfo,
  ActionMap actionMap,
) {
  if (
      // If there's already an action, don't attempt to set a CLICKONLY
      event_info_lib.getAction(eventInfo) != null ||
          // Only attempt CLICKONLY if the type is CLICK
          event_info_lib.getEventType(eventInfo) != EventType.click ||
          // a11y clicks are never CLICKONLY
          event_info_lib.getA11yClickKey(eventInfo) == true ||
          actionMap[EventType.clickonly] == null) {
    return;
  }
  event_info_lib.setEventType(eventInfo, EventType.clickonly);
  event_info_lib.setAction(
    eventInfo,
    actionMap[EventType.clickonly]!,
    actionElement,
  );
}
