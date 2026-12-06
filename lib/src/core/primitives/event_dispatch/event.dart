// Port of angular/packages/core/primitives/event-dispatch/src/event.ts
//
// Legacy DOM APIs (`which`, `keyCode`, `metaKey`, `relatedTarget`, `type` on
// arbitrary elements, ...) are read as untyped JS properties, mirroring the
// `(e as any).xxx` accesses of the TypeScript source, so that synthetic
// event-like objects (see [createMouseSpecialEvent]) work too.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'event_handler.dart';
import 'event_type.dart';
import 'js_util.dart';
import 'key_code.dart';

/// Gets a browser event type, if it would differ from the JSAction event type.
String getBrowserEventType(String eventType) {
  // Mouseenter and mouseleave events are not handled directly because they
  // are not available everywhere. In browsers where they are available, they
  // don't bubble and aren't visible at the container boundary. Instead, we
  // synthesize the mouseenter and mouseleave events from mouseover and
  // mouseout events, respectively. Cf. eventcontract.js.
  if (eventType == EventType.mouseenter) {
    return EventType.mouseover;
  } else if (eventType == EventType.mouseleave) {
    return EventType.mouseout;
  } else if (eventType == EventType.pointerenter) {
    return EventType.pointerover;
  } else if (eventType == EventType.pointerleave) {
    return EventType.pointerout;
  }
  return eventType;
}

/// Registers the event handler function with the given DOM element for
/// the given event type.
///
/// [passive]: A boolean value that, if `true`, indicates that the function
/// specified by [handler] will never call `preventDefault()`.
///
/// Returns the information needed to uninstall the event handler eventually.
EventHandlerInfo addEventListener(
  web.Element element,
  String eventType,
  void Function(web.Event event) handler, [
  bool? passive,
]) {
  // All event handlers are registered in the bubbling
  // phase.
  //
  // All browsers support focus and blur, but these events only are propagated
  // in the capture phase. Very legacy browsers do not support focusin or
  // focusout.
  //
  // It would be a bad idea to register all event handlers in the
  // capture phase because then regular onclick handlers would not be
  // executed at all on events that trigger a jsaction. That's not
  // entirely what we want, at least for now.
  //
  // Error and load events (i.e. on images) do not bubble so they are also
  // handled in the capture phase.
  var capture = false;

  if (isCaptureEventType(eventType)) {
    capture = true;
  }

  final jsHandler = handler.toJS;
  final JSAny options = passive != null
      ? (JSObject()
        ..['capture'] = capture.toJS
        ..['passive'] = passive.toJS)
      : capture.toJS;
  element.addEventListener(eventType, jsHandler, options);

  return EventHandlerInfo(
    eventType: eventType,
    handler: jsHandler,
    capture: capture,
    passive: passive,
  );
}

/// Removes the event handler for the given event from the element.
///
/// [info] is the information needed to deregister the handler, as returned by
/// [addEventListener], above.
void removeEventListener(web.Element element, EventHandlerInfo info) {
  if (isTruthy(readProperty(element, 'removeEventListener'))) {
    // It's worth noting that some browser releases have been inconsistent on
    // this, and unless you have specific reasons otherwise, it's probably wise
    // to use the same values used for the call to addEventListener() when
    // calling removeEventListener().
    final JSAny options = info.passive != null
        ? (JSObject()..['capture'] = info.capture.toJS)
        : info.capture.toJS;
    element.removeEventListener(info.eventType, info.handler, options);
    // `detachEvent` is an old DOM API.
  } else if (isTruthy(readProperty(element, 'detachEvent'))) {
    // `detachEvent` is an old DOM API.
    element.callMethod<JSAny?>(
      'detachEvent'.toJS,
      'on${info.eventType}'.toJS,
      info.handler,
    );
  }
}

/// Cancels propagation of an event.
void stopPropagation(web.Event e) {
  if (isTruthy(readProperty(e, 'stopPropagation'))) {
    e.stopPropagation();
  } else {
    e['cancelBubble'] = true.toJS;
  }
}

/// Prevents the default action of an event.
void preventDefault(web.Event e) {
  if (isTruthy(readProperty(e, 'preventDefault'))) {
    e.preventDefault();
  } else {
    e['returnValue'] = false.toJS;
  }
}

/// Gets the target Element of the event. In Firefox, a text node may appear as
/// the target of the event, in which case we return the parent element of the
/// text node.
web.Element getTarget(web.Event e) {
  var el = e.target as web.Element;

  // In Firefox, the event may have a text node as its target. We always
  // want the parent Element the text node belongs to, however.
  if (!isTruthy(readProperty(el, 'getAttribute')) &&
      isTruthy(readProperty(el, 'parentNode'))) {
    el = readProperty(el, 'parentNode') as web.Element;
  }

  return el;
}

bool get _hasNavigator => globalContext.has('navigator');

String get _userAgent => web.window.navigator.userAgent;

/// Whether we are on a Mac. Not pulling in useragent just for this.
bool _isMac = _hasNavigator && _userAgent.contains('Macintosh');

/// Determines and returns whether the given event (which is assumed to be a
/// click event) is a middle click.
/// NOTE: There is not a consistent way to identify middle click
/// http://www.unixpapa.com/js/mouse.html
bool _isMiddleClick(web.Event e) {
  final which = readProperty(e, 'which');
  return
      // `which` is an old DOM API.
      numberProperty(e, 'which') == 2 ||
          // `which` is an old DOM API.
          (which == null &&
              // `button` is an old DOM API.
              numberProperty(e, 'button') == 4); // middle click for IE
}

/// Determines and returns whether the given event (which is assumed
/// to be a click event) is modified. A middle click is considered a modified
/// click to retain the default browser action, which opens a link in a new tab.
bool isModifiedClickEvent(web.Event e) {
  return
      // `metaKey` is an old DOM API.
      (_isMac && isTruthy(readProperty(e, 'metaKey'))) ||
          // `ctrlKey` is an old DOM API.
          (!_isMac && isTruthy(readProperty(e, 'ctrlKey'))) ||
          _isMiddleClick(e) ||
          // `shiftKey` is an old DOM API.
          isTruthy(readProperty(e, 'shiftKey'));
}

/// Whether we are on WebKit (e.g., Chrome).
final bool isWebKit = _hasNavigator &&
    !_userAgent.contains('Opera') &&
    _userAgent.contains('WebKit');

/// Whether we are on IE.
final bool isIe = _hasNavigator &&
    (_userAgent.contains('MSIE') || _userAgent.contains('Trident'));

/// Whether we are on Gecko (e.g., Firefox).
final bool isGecko = _hasNavigator &&
    !RegExp('Opera|WebKit').hasMatch(_userAgent) &&
    web.window.navigator.product.contains('Gecko');

/// Determines and returns whether the given element is a valid target for
/// keypress/keydown DOM events that act like regular DOM clicks.
bool isValidActionKeyTarget(web.Element el) {
  if (!el.has('getAttribute')) {
    return false;
  }
  if (_isTextControl(el)) {
    return false;
  }
  if (_isNativelyActivatable(el)) {
    return false;
  }
  // `isContentEditable` is an old DOM API.
  if (isTruthy(readProperty(el, 'isContentEditable'))) {
    return false;
  }

  return true;
}

/// Whether an event has a modifier key activated.
bool _hasModifierKey(web.Event e) {
  return
      // `ctrlKey` is an old DOM API.
      isTruthy(readProperty(e, 'ctrlKey')) ||
          // `shiftKey` is an old DOM API.
          isTruthy(readProperty(e, 'shiftKey')) ||
          // `altKey` is an old DOM API.
          isTruthy(readProperty(e, 'altKey')) ||
          // `metaKey` is an old DOM API.
          isTruthy(readProperty(e, 'metaKey'));
}

/// Determines and returns whether the given event has a target that already
/// has event handlers attached because it is a native HTML control. Used to
/// determine if preventDefault should be called when isActionKeyEvent is true.
bool shouldCallPreventDefaultOnNativeHtmlControl(web.Event e) {
  final el = getTarget(e);
  final tagName = el.tagName.toUpperCase();
  final role = (el.getAttribute('role') ?? '').toUpperCase();

  if (tagName == 'BUTTON' || role == 'BUTTON') {
    return true;
  }
  if (!isNativeHtmlControl(el)) {
    return false;
  }
  if (tagName == 'A') {
    return false;
  }
  // Fix for physical d-pads on feature phone platforms; the native event
  // (ie. isTrusted: true) needs to fire to show the OPTION list. See
  // b/135288469 for more info.
  if (tagName == 'SELECT') {
    return false;
  }
  if (_processSpace(el)) {
    return false;
  }
  if (_isTextControl(el)) {
    return false;
  }
  return true;
}

/// `e.which || e.keyCode` (`null` when both are missing).
num? _whichOrKeyCode(web.Event e) {
  // `which` is an old DOM API.
  final which = numberProperty(e, 'which');
  if (which != null && which != 0 && !which.isNaN) return which;
  // `keyCode` is an old DOM API.
  return numberProperty(e, 'keyCode');
}

/// Determines and returns whether the given event acts like a regular DOM
/// click, and should be handled instead of the click.  If this returns true,
/// the caller will call preventDefault() to prevent a possible duplicate
/// event. This is represented by a keypress (keydown on Gecko browsers) on
/// Enter or Space key.
bool isActionKeyEvent(web.Event e) {
  var key = _whichOrKeyCode(e);
  if (key == null || key == 0 || key.isNaN) {
    final eventKey = nonEmptyStringProperty(e, 'key');
    if (eventKey != null) {
      key = _actionKeyToKeyCode[eventKey];
    }
  }
  if (isWebKit && key == KeyCode.macEnter) {
    key = KeyCode.enter;
  }
  if (key != KeyCode.enter && key != KeyCode.space) {
    return false;
  }
  final el = getTarget(e);
  if (e.type != EventType.keydown ||
      !isValidActionKeyTarget(el) ||
      _hasModifierKey(e)) {
    return false;
  }

  // For <input type="checkbox">, we must only handle the browser's native
  // click event, so that the browser can toggle the checkbox.
  if (_processSpace(el) && key == KeyCode.space) {
    return false;
  }

  // If this element is non-focusable, ignore stray keystrokes (b/18337209)
  // Sscreen readers can move without tab focus, so any tabIndex is focusable.
  // See B/21809604
  if (!_isFocusable(el)) {
    return false;
  }

  final type = (el.getAttribute('role').orNullIfEmpty ??
          nonEmptyStringProperty(el, 'type') ??
          el.tagName)
      .toUpperCase();
  final trigger = identifierToKeyTriggerMapping[type];
  final isSpecificTriggerKey = trigger != null && trigger % key! == 0;
  final isDefaultTriggerKey =
      !identifierToKeyTriggerMapping.containsKey(type) && key == KeyCode.enter;
  final hasType =
      el.tagName.toUpperCase() != 'INPUT' || isTruthy(readProperty(el, 'type'));
  return (isSpecificTriggerKey || isDefaultTriggerKey) && hasType;
}

extension on String? {
  String? get orNullIfEmpty {
    final self = this;
    return self == null || self.isEmpty ? null : self;
  }
}

/// Checks whether a DOM element can receive keyboard focus.
/// This code is based on goog.dom.isFocusable, but simplified since we
/// shouldn't care about visibility if we're already handling a keyboard event.
bool _isFocusable(web.Element el) {
  return (_nativelyFocusableElements.containsKey(el.tagName) ||
          _hasSpecifiedTabIndex(el)) &&
      !isTruthy(readProperty(el, 'disabled'));
}

/// Whether the element has a specified tab index.
bool _hasSpecifiedTabIndex(web.Element element) {
  // IE returns 0 for an unset tabIndex, so we must use getAttributeNode(),
  // which returns an object with a 'specified' property if tabIndex is
  // specified.  This works on other browsers, too.
  final attrNode = element.getAttributeNode('tabindex'); // Must be lowercase!
  return attrNode != null && attrNode.specified;
}

/// Element tagnames that are focusable by default.
const Map<String, int> _nativelyFocusableElements = {
  'A': 1,
  'INPUT': 1,
  'TEXTAREA': 1,
  'SELECT': 1,
  'BUTTON': 1,
};

/// Returns true, if the Space key was pressed.
bool isSpaceKeyEvent(web.Event e) {
  final key = _whichOrKeyCode(e);
  final el = getTarget(e);
  final elementName =
      (nonEmptyStringProperty(el, 'type') ?? el.tagName).toUpperCase();
  return key == KeyCode.space && elementName != 'CHECKBOX';
}

/// Determines whether the event corresponds to a non-bubbling mouse
/// event type (mouseenter, mouseleave, pointerenter, and pointerleave).
///
/// During mouseover (mouseenter) and pointerover (pointerenter), the
/// relatedTarget is the element being entered from. During mouseout
/// (mouseleave) and pointerout (pointerleave), the relatedTarget is the
/// element being exited to.
///
/// In both cases, if relatedTarget is outside target, then the corresponding
/// special event has occurred, otherwise it hasn't.
///
/// [e] is the mouseover/mouseout event, [type] the type of the mouse special
/// event and [element] the element on which the jsaction for the
/// mouseenter/mouseleave event is defined.
bool isMouseSpecialEvent(web.Event e, String type, web.Element element) {
  // `relatedTarget` is an old DOM API.
  final related = readProperty(e, 'relatedTarget') as web.Node?;

  return ((e.type == EventType.mouseover && type == EventType.mouseenter) ||
          (e.type == EventType.mouseout && type == EventType.mouseleave) ||
          (e.type == EventType.pointerover && type == EventType.pointerenter) ||
          (e.type == EventType.pointerout && type == EventType.pointerleave)) &&
      (related == null || (related != element && !element.contains(related)));
}

/// Creates a new EventLike object for a mouseenter/mouseleave event that's
/// derived from the original corresponding mouseover/mouseout event.
///
/// [target] is the element on which the jsaction for the
/// mouseenter/mouseleave event is defined. Returns a modified event-like
/// object copied from the event object passed into this function.
web.Event createMouseSpecialEvent(web.Event e, web.Element target) {
  // We have to create a copy of the event object because we need to mutate
  // its fields. We do this for the special mouse events because the event
  // target needs to be retargeted to the action element rather than the real
  // element (since we are simulating the special mouse events with mouseover/
  // mouseout).
  //
  // Since we're making a copy anyways, we might as well attempt to convert
  // this event into a pseudo-real mouseenter/mouseleave event by adjusting
  // its type.
  final copy = JSObject();
  for (final property in forInKeys(e)) {
    if (property == 'srcElement' || property == 'target') {
      continue;
    }
    // Making a copy requires iterating through all properties of `Event`.
    final value = readProperty(e, property);
    if (value != null && value.typeofEquals('function')) {
      continue;
    }
    copy[property] = value;
  }
  if (e.type == EventType.mouseover) {
    copy['type'] = EventType.mouseenter.toJS;
  } else if (e.type == EventType.mouseout) {
    copy['type'] = EventType.mouseleave.toJS;
  } else if (e.type == EventType.pointerover) {
    copy['type'] = EventType.pointerenter.toJS;
  } else {
    copy['type'] = EventType.pointerleave.toJS;
  }
  copy['target'] = target;
  copy['srcElement'] = target;
  copy['bubbles'] = false.toJS;
  copy['_originalEvent'] = e;
  return copy as web.Event;
}

/// Touch data extracted from a touch event (see [getTouchData]).
typedef TouchData = ({num clientX, num clientY, num screenX, num screenY});

/// Returns touch data extracted from the touch event: clientX, clientY,
/// screenX and screenY. If the event has no touch information at all, the
/// returned value is null.
TouchData? getTouchData(web.TouchEvent event) {
  JSObject? firstTouch(String listName) {
    final list = readProperty(event, listName);
    if (!isTruthy(list)) return null;
    final touch = (list as JSObject).getProperty<JSAny?>(0.toJS);
    return isTruthy(touch) ? touch as JSObject : null;
  }

  final touch = firstTouch('changedTouches') ?? firstTouch('touches');
  if (touch == null) {
    return null;
  }
  return (
    clientX: numberProperty(touch, 'clientX') ?? 0,
    clientY: numberProperty(touch, 'clientY') ?? 0,
    screenX: numberProperty(touch, 'screenX') ?? 0,
    screenY: numberProperty(touch, 'screenY') ?? 0,
  );
}

/// Creates a new EventLike object for a "click" event that's derived from the
/// original corresponding "touchend" event for a fast-click implementation.
///
/// It takes a touch event, adds common fields found in a click event and
/// changes the type to 'click', so that the resulting event looks more like
/// a real click event.
web.MouseEvent recreateTouchEventAsClick(web.TouchEvent event) {
  final click = JSObject();
  click['originalEventType'] = event.type.toJS;
  click['type'] = EventType.click.toJS;
  for (final property in forInKeys(event)) {
    if (property == 'type' || property == 'srcElement') {
      continue;
    }
    // Making a copy requires iterating through all properties of `TouchEvent`.
    final value = readProperty(event, property);
    if (value != null && value.typeofEquals('function')) {
      continue;
    }
    click[property] = value;
  }

  // Ensure that the event has the most recent timestamp. This timestamp
  // may be used in the future to validate or cancel subsequent click events.
  click['timeStamp'] = dateNow().toJS;

  // Emulate preventDefault and stopPropagation behavior
  click['defaultPrevented'] = false.toJS;
  click['preventDefault'] = _syntheticPreventDefault;
  click['_propagationStopped'] = false.toJS;
  click['stopPropagation'] = _syntheticStopPropagation;

  // Emulate click coordinates using touch info
  final touch = getTouchData(event);
  if (touch != null) {
    click['clientX'] = touch.clientX.toJS;
    click['clientY'] = touch.clientY.toJS;
    click['screenX'] = touch.screenX.toJS;
    click['screenY'] = touch.screenY.toJS;
  }
  return click as web.MouseEvent;
}

/// An implementation of "preventDefault" for a synthesized event. Simply
/// sets "defaultPrevented" property to true.
final JSFunction _syntheticPreventDefault = ((JSObject self) {
  self['defaultPrevented'] = true.toJS;
}).toJSCaptureThis;

/// An implementation of "stopPropagation" for a synthesized event. It simply
/// sets a synthetic non-standard "_propagationStopped" property to true.
final JSFunction _syntheticStopPropagation = ((JSObject self) {
  self['_propagationStopped'] = true.toJS;
}).toJSCaptureThis;

/// Mapping of KeyboardEvent.key values to
/// KeyCode values.
const Map<String, int> _actionKeyToKeyCode = {
  'Enter': KeyCode.enter,
  ' ': KeyCode.space,
};

/// Mapping of HTML element identifiers (ARIA role, type, or tagName) to the
/// keys (enter and/or space) that should activate them. A value of zero means
/// that both should activate them.
///
/// Angular: `IDENTIFIER_TO_KEY_TRIGGER_MAPPING`.
const Map<String, int> identifierToKeyTriggerMapping = {
  'A': KeyCode.enter,
  'BUTTON': 0,
  'CHECKBOX': KeyCode.space,
  'COMBOBOX': KeyCode.enter,
  'FILE': 0,
  'GRIDCELL': KeyCode.enter,
  'LINK': KeyCode.enter,
  'LISTBOX': KeyCode.enter,
  'MENU': 0,
  'MENUBAR': 0,
  'MENUITEM': 0,
  'MENUITEMCHECKBOX': 0,
  'MENUITEMRADIO': 0,
  'OPTION': 0,
  'RADIO': KeyCode.space,
  'RADIOGROUP': KeyCode.space,
  'RESET': 0,
  'SUBMIT': 0,
  'SWITCH': KeyCode.space,
  'TAB': 0,
  'TREE': KeyCode.enter,
  'TREEITEM': KeyCode.enter,
};

/// Returns whether or not to process space based on the type of the element;
/// checks to make sure that type is not null.
bool _processSpace(web.Element element) {
  final type = (element.getAttribute('type').orNullIfEmpty ?? element.tagName)
      .toUpperCase();
  return _processSpaceTypes.containsKey(type);
}

/// Returns whether or not the given element is a text control.
bool _isTextControl(web.Element el) {
  final type =
      (el.getAttribute('type').orNullIfEmpty ?? el.tagName).toUpperCase();
  return _textControls.containsKey(type);
}

/// Returns if the given element is a native HTML control.
///
/// Angular: `isNativeHTMLControl`.
bool isNativeHtmlControl(web.Element el) {
  return _nativeHtmlControls.containsKey(el.tagName.toUpperCase());
}

/// Returns if the given element is natively activatable. Browsers emit click
/// events for natively activatable elements, even when activated via keyboard.
/// For these elements, we don't need to raise a11y click events.
bool _isNativelyActivatable(web.Element el) {
  final type = nonEmptyStringProperty(el, 'type');
  return el.tagName.toUpperCase() == 'BUTTON' ||
      (type != null && type.toUpperCase() == 'FILE');
}

/// HTML <input> types (not ARIA roles) which will auto-trigger a click event
/// for the Space key, with side-effects. We will not call preventDefault if
/// space is pressed, nor will we raise a11y click events.  For all other
/// elements, we can suppress the default event (which has no desired
/// side-effects) and handle the keydown ourselves.
const Map<String, bool> _processSpaceTypes = {
  'CHECKBOX': true,
  'FILE': true,
  'OPTION': true,
  'RADIO': true,
};

/// TagNames and Input types for which to not process enter/space as click.
const Map<String, bool> _textControls = {
  'COLOR': true,
  'DATE': true,
  'DATETIME': true,
  'DATETIME-LOCAL': true,
  'EMAIL': true,
  'MONTH': true,
  'NUMBER': true,
  'PASSWORD': true,
  'RANGE': true,
  'SEARCH': true,
  'TEL': true,
  'TEXT': true,
  'TEXTAREA': true,
  'TIME': true,
  'URL': true,
  'WEEK': true,
};

/// TagNames that are native HTML controls.
const Map<String, bool> _nativeHtmlControls = {
  'A': true,
  'AREA': true,
  'BUTTON': true,
  'DIALOG': true,
  'IMG': true,
  'INPUT': true,
  'LINK': true,
  'MENU': true,
  'OPTGROUP': true,
  'OPTION': true,
  'PROGRESS': true,
  'SELECT': true,
  'TEXTAREA': true,
};

/// Testing hooks for this library (Angular: the exported `testing` object).
final class EventLibTesting {
  const EventLibTesting._();

  void setIsMac(bool value) {
    _isMac = value;
  }
}

/// Exported for testing.
const EventLibTesting testing = EventLibTesting._();
