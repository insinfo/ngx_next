// Port of angular/packages/core/primitives/event-dispatch/src/action_resolver.ts
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'a11y_click.dart' as a11y_click;
import 'attribute.dart';
import 'cache.dart' as cache;
import 'char.dart';
import 'event.dart' as event_lib;
import 'event_info.dart' as event_info_lib;
import 'event_type.dart';
import 'property.dart';

/// Since maps from event to action are immutable we can use a single map
/// to represent the empty map.
final cache.ActionMap _emptyActionMap = cache.ActionMap();

/// This regular expression matches a semicolon.
final RegExp _regexpSemicolon = RegExp(r'\s*;\s*');

/// If no event type is defined, defaults to `click`.
const String _defaultEventType = EventType.click;

/// Signature of [a11y_click.updateEventInfoForA11yClick].
typedef UpdateEventInfoForA11yClick = void Function(
  event_info_lib.EventInfo eventInfo,
);

/// Signature of [a11y_click.preventDefaultForA11yClick].
typedef PreventDefaultForA11yClick = void Function(
  event_info_lib.EventInfo eventInfo,
);

/// Signature of [a11y_click.populateClickOnlyAction].
typedef PopulateClickOnlyAction = void Function(
  web.Element actionElement,
  event_info_lib.EventInfo eventInfo,
  cache.ActionMap actionMap,
);

/// Resolves actions for Events.
class ActionResolver {
  ActionResolver({
    bool syntheticMouseEventSupport = false,
    bool clickModSupport = true,
  })  : _syntheticMouseEventSupport = syntheticMouseEventSupport,
        _clickModSupport = clickModSupport;

  bool _a11yClickSupport = false;
  final bool _clickModSupport;
  final bool _syntheticMouseEventSupport;

  UpdateEventInfoForA11yClick? _updateEventInfoForA11yClick;

  PreventDefaultForA11yClick? _preventDefaultForA11yClick;

  PopulateClickOnlyAction? _populateClickOnlyAction;

  void resolveEventType(event_info_lib.EventInfo eventInfo) {
    // We distinguish modified and plain clicks in order to support the
    // default browser behavior of modified clicks on links; usually to
    // open the URL of the link in new tab or new window on ctrl/cmd
    // click. A DOM 'click' event is mapped to the jsaction 'click'
    // event iff there is no modifier present on the event. If there is
    // a modifier, it's mapped to 'clickmod' instead.
    //
    // It's allowed to omit the event in the jsaction attribute. In that
    // case, 'click' is assumed. Thus the following two are equivalent:
    //
    //   <a href="someurl" jsaction="gna.fu">
    //   <a href="someurl" jsaction="click:gna.fu">
    //
    // For unmodified clicks, EventContract invokes the jsaction
    // 'gna.fu'. For modified clicks, EventContract won't find a
    // suitable action and leave the event to be handled by the
    // browser.
    //
    // In order to also invoke a jsaction handler for a modifier click,
    // 'clickmod' needs to be used:
    //
    //   <a href="someurl" jsaction="clickmod:gna.fu">
    //
    // EventContract invokes the jsaction 'gna.fu' for modified
    // clicks. Unmodified clicks are left to the browser.
    //
    // In order to set up the event contract to handle both clickonly and
    // clickmod, only addEvent(EventType.CLICK) is necessary.
    //
    // In order to set up the event contract to handle click,
    // addEvent() is necessary for CLICK, KEYDOWN, and KEYPRESS event types.  If
    // a11y click support is enabled, addEvent() will set up the appropriate key
    // event handler automatically.
    if (_clickModSupport &&
        event_info_lib.getEventType(eventInfo) == EventType.click &&
        event_lib.isModifiedClickEvent(event_info_lib.getEvent(eventInfo))) {
      event_info_lib.setEventType(eventInfo, EventType.clickmod);
    } else if (_a11yClickSupport) {
      _updateEventInfoForA11yClick!(eventInfo);
    }
  }

  void resolveAction(event_info_lib.EventInfo eventInfo) {
    if (event_info_lib.getResolved(eventInfo) == true) {
      return;
    }
    _populateAction(eventInfo, event_info_lib.getTargetElement(eventInfo));
    event_info_lib.setResolved(eventInfo, true);
  }

  void resolveParentAction(event_info_lib.EventInfo eventInfo) {
    final action = event_info_lib.getAction(eventInfo);
    final actionElement =
        action != null ? event_info_lib.getActionElement(action) : null;
    event_info_lib.unsetAction(eventInfo);
    final parentNode =
        actionElement != null ? _getParentNode(actionElement) : null;
    if (parentNode == null) {
      return;
    }
    _populateAction(eventInfo, parentNode);
  }

  /// Searches for a jsaction that the DOM event maps to and creates an
  /// object containing event information used for dispatching by
  /// jsaction.Dispatcher. This method populates the `action` and
  /// `actionElement` fields of the EventInfo object passed in by finding the
  /// first jsaction attribute above the target Node of the event, and below
  /// the container Node, that specifies a jsaction for the event
  /// type. If no such jsaction is found, then action is undefined.
  ///
  /// [eventInfo] is the `EventInfo` to set `action` and `actionElement` if an
  /// action is found on any `Element` in the path of the `Event`.
  void _populateAction(
    event_info_lib.EventInfo eventInfo,
    web.Element currentTarget,
  ) {
    web.Element? actionElement = currentTarget;
    while (actionElement != null &&
        actionElement != event_info_lib.getContainer(eventInfo)) {
      if (actionElement.nodeType == web.Node.ELEMENT_NODE) {
        _populateActionOnElement(actionElement, eventInfo);
      }

      if (event_info_lib.getAction(eventInfo) != null) {
        // An event is handled by at most one jsaction. Thus we stop at the
        // first matching jsaction specified in a jsaction attribute up the
        // ancestor chain of the event target node.
        break;
      }
      actionElement = _getParentNode(actionElement);
    }

    final action = event_info_lib.getAction(eventInfo);
    if (action == null) {
      // No action found.
      return;
    }

    if (_a11yClickSupport) {
      _preventDefaultForA11yClick!(eventInfo);
    }

    // We attempt to handle the mouseenter/mouseleave events here by
    // detecting whether the mouseover/mouseout events correspond to
    // entering/leaving an element.
    if (_syntheticMouseEventSupport) {
      final eventType = event_info_lib.getEventType(eventInfo);
      if (eventType == EventType.mouseenter ||
          eventType == EventType.mouseleave ||
          eventType == EventType.pointerenter ||
          eventType == EventType.pointerleave) {
        // We attempt to handle the mouseenter/mouseleave events here by
        // detecting whether the mouseover/mouseout events correspond to
        // entering/leaving an element.
        if (event_lib.isMouseSpecialEvent(
          event_info_lib.getEvent(eventInfo),
          eventType,
          event_info_lib.getActionElement(action),
        )) {
          // If both mouseover/mouseout and mouseenter/mouseleave events are
          // enabled, two separate handlers for mouseover/mouseout are
          // registered. Both handlers will see the same event instance
          // so we create a copy to avoid interfering with the dispatching of
          // the mouseover/mouseout event.
          final copiedEvent = event_lib.createMouseSpecialEvent(
            event_info_lib.getEvent(eventInfo),
            event_info_lib.getActionElement(action),
          );
          event_info_lib.setEvent(eventInfo, copiedEvent);
          // Since the mouseenter/mouseleave events do not bubble, the target
          // of the event is technically the `actionElement` (the node with the
          // `jsaction` attribute)
          event_info_lib.setTargetElement(
            eventInfo,
            event_info_lib.getActionElement(action),
          );
        } else {
          event_info_lib.unsetAction(eventInfo);
        }
      }
    }
  }

  /// Walk to the parent node, unless the node has a different owner in
  /// which case we walk to the owner. Attempt to walk to host of a
  /// shadow root if needed.
  web.Element? _getParentNode(web.Element element) {
    final owner = element.getProperty<JSAny?>(Property.owner.toJS);
    if (owner != null && owner.isTruthy.toDart) {
      return owner as web.Element;
    }
    final parentNode = element.parentNode;
    if (parentNode?.nodeName == '#document-fragment') {
      return parentNode!.getProperty<web.Element?>('host'.toJS);
    }
    return parentNode as web.Element?;
  }

  /// Accesses the jsaction map on a node and retrieves the name of the
  /// action the given event is mapped to, if any. It parses the
  /// attribute value and stores it in a property on the node for
  /// subsequent retrieval without re-parsing and re-accessing the
  /// attribute.
  ///
  /// [actionElement] is the DOM node to retrieve the jsaction map from and
  /// [eventInfo] the `EventInfo` to set `action` and `actionElement` if an
  /// action is found on the `actionElement`.
  void _populateActionOnElement(
    web.Element actionElement,
    event_info_lib.EventInfo eventInfo,
  ) {
    final actionMap = _parseActions(actionElement);

    final actionName = actionMap[event_info_lib.getEventType(eventInfo)];
    if (actionName != null) {
      event_info_lib.setAction(eventInfo, actionName, actionElement);
    }

    if (_a11yClickSupport) {
      _populateClickOnlyAction!(actionElement, eventInfo, actionMap);
    }
  }

  /// Parses and caches an element's jsaction element into a map.
  ///
  /// This is primarily for internal use.
  ///
  /// [actionElement] is the DOM node to retrieve the jsaction map from.
  /// Returns a map from event to qualified name of the jsaction bound to it.
  cache.ActionMap _parseActions(web.Element actionElement) {
    var actionMap = cache.get(actionElement);
    if (actionMap == null) {
      final jsactionAttributeValue =
          actionElement.getAttribute(Attribute.jsaction);
      if (jsactionAttributeValue == null || jsactionAttributeValue.isEmpty) {
        actionMap = _emptyActionMap;
        cache.set(actionElement, actionMap);
      } else {
        actionMap = cache.getParsed(jsactionAttributeValue);
        if (actionMap == null) {
          actionMap = cache.ActionMap();
          final values = jsactionAttributeValue.split(_regexpSemicolon);
          for (var idx = 0; idx < values.length; idx++) {
            final value = values[idx];
            if (value.isEmpty) {
              continue;
            }
            final colon = value.indexOf(Char.eventActionSeparator);
            final hasColon = colon != -1;
            final type =
                hasColon ? value.substring(0, colon).trim() : _defaultEventType;
            final action = hasColon ? value.substring(colon + 1).trim() : value;
            actionMap[type] = action;
          }
          cache.setParsed(jsactionAttributeValue, actionMap);
        }
        cache.set(actionElement, actionMap);
      }
    }
    return actionMap;
  }

  void addA11yClickSupport(
    UpdateEventInfoForA11yClick updateEventInfoForA11yClick,
    PreventDefaultForA11yClick preventDefaultForA11yClick,
    PopulateClickOnlyAction populateClickOnlyAction,
  ) {
    _a11yClickSupport = true;
    _updateEventInfoForA11yClick = updateEventInfoForA11yClick;
    _preventDefaultForA11yClick = preventDefaultForA11yClick;
    _populateClickOnlyAction = populateClickOnlyAction;
  }
}
