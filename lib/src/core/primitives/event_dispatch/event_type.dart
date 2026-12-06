// Port of angular/packages/core/primitives/event-dispatch/src/event_type.ts
//
// VM-safe: no package:web / dart:js_interop imports, so the server renderer
// can decide which events to record in the early event contract.

/// Names of events that are special to jsaction. These are not all
/// event types that are legal to use in either HTML or the addEvent()
/// API, but these are the ones that are treated specially. All other
/// DOM events can be used in either addEvent() or in the value of the
/// jsaction attribute. Beware of browser specific events or events
/// that don't bubble though: If they are not mentioned here, then
/// event contract doesn't work around their peculiarities.
///
/// Angular's `EventType` object; members use Dart-style names
/// (`EventType.CLICK` -> `EventType.click`).
abstract final class EventType {
  /// Mouse middle click, introduced in Chrome 55 and not yet supported on
  /// other browsers.
  static const String auxclick = 'auxclick';

  /// The change event fired by browsers when the `value` attribute of input,
  /// select, and textarea elements are changed.
  static const String change = 'change';

  /// The click event. In addEvent() refers to all click events, in the
  /// jsaction attribute it refers to the unmodified click and Enter/Space
  /// keypress events.  In the latter case, a jsaction click will be triggered,
  /// for accessibility reasons.  See clickmod and clickonly, below.
  static const String click = 'click';

  /// Specifies the jsaction for a modified click event (i.e. a mouse
  /// click with the modifier key Cmd/Ctrl pressed). This event isn't
  /// separately enabled in addEvent(), because in the DOM, it's just a
  /// click event.
  static const String clickmod = 'clickmod';

  /// Specifies the jsaction for a click-only event.  Click-only doesn't take
  /// into account the case where an element with focus receives an Enter/Space
  /// keypress.  This event isn't separately enabled in addEvent().
  static const String clickonly = 'clickonly';

  /// The dblclick event.
  static const String dblclick = 'dblclick';

  /// Focus doesn't bubble, but you can use it in addEvent() and
  /// jsaction anyway. EventContract does the right thing under the
  /// hood.
  static const String focus = 'focus';

  /// This event only exists in IE. For addEvent() and jsaction, use
  /// focus instead; EventContract does the right thing even though
  /// focus doesn't bubble.
  static const String focusin = 'focusin';

  /// Analog to focus.
  static const String blur = 'blur';

  /// Analog to focusin.
  static const String focusout = 'focusout';

  /// Submit doesn't bubble, so it cannot be used with event
  /// contract. However, the browser helpfully fires a click event on
  /// the submit button of a form (even if the form is not submitted by
  /// a click on the submit button). So you should handle click on the
  /// submit button instead.
  static const String submit = 'submit';

  /// The keydown event. In addEvent() and non-click jsaction it represents the
  /// regular DOM keydown event. It represents click actions in non-Gecko
  /// browsers.
  static const String keydown = 'keydown';

  /// The keypress event. In addEvent() and non-click jsaction it represents the
  /// regular DOM keypress event. It represents click actions in Gecko browsers.
  static const String keypress = 'keypress';

  /// The keyup event. In addEvent() and non-click jsaction it represents the
  /// regular DOM keyup event. It represents click actions in non-Gecko
  /// browsers.
  static const String keyup = 'keyup';

  /// The mouseup event. Can either be used directly or used implicitly to
  /// capture mouseup events. In addEvent(), it represents a regular DOM
  /// mouseup event.
  static const String mouseup = 'mouseup';

  /// The mousedown event. Can either be used directly or used implicitly to
  /// capture mouseenter events. In addEvent(), it represents a regular DOM
  /// mouseover event.
  static const String mousedown = 'mousedown';

  /// The mouseover event. Can either be used directly or used implicitly to
  /// capture mouseenter events. In addEvent(), it represents a regular DOM
  /// mouseover event.
  static const String mouseover = 'mouseover';

  /// The mouseout event. Can either be used directly or used implicitly to
  /// capture mouseover events. In addEvent(), it represents a regular DOM
  /// mouseout event.
  static const String mouseout = 'mouseout';

  /// The mouseenter event. Does not bubble and fires individually on each
  /// element being entered within a DOM tree.
  static const String mouseenter = 'mouseenter';

  /// The mouseleave event. Does not bubble and fires individually on each
  /// element being entered within a DOM tree.
  static const String mouseleave = 'mouseleave';

  /// The mousemove event.
  static const String mousemove = 'mousemove';

  /// The pointerup event. Can either be used directly or used implicitly to
  /// capture pointerup events. In addEvent(), it represents a regular DOM
  /// pointerup event.
  static const String pointerup = 'pointerup';

  /// The pointerdown event. Can either be used directly or used implicitly to
  /// capture pointerenter events. In addEvent(), it represents a regular DOM
  /// mouseover event.
  static const String pointerdown = 'pointerdown';

  /// The pointerover event. Can either be used directly or used implicitly to
  /// capture pointerenter events. In addEvent(), it represents a regular DOM
  /// pointerover event.
  static const String pointerover = 'pointerover';

  /// The pointerout event. Can either be used directly or used implicitly to
  /// capture pointerover events. In addEvent(), it represents a regular DOM
  /// pointerout event.
  static const String pointerout = 'pointerout';

  /// The pointerenter event. Does not bubble and fires individually on each
  /// element being entered within a DOM tree.
  static const String pointerenter = 'pointerenter';

  /// The pointerleave event. Does not bubble and fires individually on each
  /// element being entered within a DOM tree.
  static const String pointerleave = 'pointerleave';

  /// The pointermove event.
  static const String pointermove = 'pointermove';

  /// The pointercancel event.
  static const String pointercancel = 'pointercancel';

  /// The gotpointercapture event is fired when
  /// Element.setPointerCapture(pointerId) is called on a mouse input, or
  /// implicitly when a touch input begins.
  static const String gotpointercapture = 'gotpointercapture';

  /// The lostpointercapture event is fired when
  /// Element.releasePointerCapture(pointerId) is called, or implicitly after a
  /// touch input ends.
  static const String lostpointercapture = 'lostpointercapture';

  /// The error event. The error event doesn't bubble, but you can use it in
  /// addEvent() and jsaction anyway. EventContract does the right thing under
  /// the hood (except in IE8 which does not use error events).
  static const String error = 'error';

  /// The load event. The load event doesn't bubble, but you can use it in
  /// addEvent() and jsaction anyway. EventContract does the right thing
  /// under the hood.
  static const String load = 'load';

  /// The unload event.
  static const String unload = 'unload';

  /// The touchstart event. Bubbles, will only ever fire in browsers with
  /// touch support.
  static const String touchstart = 'touchstart';

  /// The touchend event. Bubbles, will only ever fire in browsers with
  /// touch support.
  static const String touchend = 'touchend';

  /// The touchmove event. Bubbles, will only ever fire in browsers with
  /// touch support.
  static const String touchmove = 'touchmove';

  /// The input event.
  static const String input = 'input';

  /// The scroll event.
  static const String scroll = 'scroll';

  /// The toggle event. The toggle event doesn't bubble, but you can use it in
  /// addEvent() and jsaction anyway. EventContract does the right thing
  /// under the hood.
  static const String toggle = 'toggle';

  /// A custom event. The actual custom event type is declared as the 'type'
  /// field in the event details. Supported in Firefox 6+, IE 9+, and all Chrome
  /// versions.
  ///
  /// This is an internal name. Users should use jsaction's fireCustomEvent to
  /// fire custom events instead of relying on this type to create them.
  static const String custom = '_custom';
}

/// All event types that do not bubble or capture and need a polyfill.
///
/// Angular: `MOUSE_SPECIAL_EVENT_TYPES`.
const List<String> mouseSpecialEventTypes = [
  EventType.mouseenter,
  EventType.mouseleave,
  'pointerenter',
  'pointerleave',
];

/// All event types that are registered in the bubble phase.
///
/// Angular: `BUBBLE_EVENT_TYPES`.
const List<String> bubbleEventTypes = [
  EventType.click,
  EventType.dblclick,
  EventType.focusin,
  EventType.focusout,
  EventType.keydown,
  EventType.keyup,
  EventType.keypress,
  EventType.mouseover,
  EventType.mouseout,
  EventType.submit,
  EventType.touchstart,
  EventType.touchend,
  EventType.touchmove,
  'touchcancel',

  'auxclick',
  'change',
  'compositionstart',
  'compositionupdate',
  'compositionend',
  'beforeinput',
  'input',
  'select',

  'copy',
  'cut',
  'paste',
  'mousedown',
  'mouseup',
  'wheel',
  'contextmenu',

  'dragover',
  'dragenter',
  'dragleave',
  'drop',
  'dragstart',
  'dragend',

  'pointerdown',
  'pointermove',
  'pointerup',
  'pointercancel',
  'pointerover',
  'pointerout',
  'gotpointercapture',
  'lostpointercapture',

  // Video events.
  'ended',
  'loadedmetadata',

  // Page visibility events.
  'pagehide',
  'pageshow',
  'visibilitychange',

  // Content visibility events.
  'beforematch',
];

/// All event types that are registered in the capture phase.
///
/// Angular: `CAPTURE_EVENT_TYPES`.
const List<String> captureEventTypes = [
  EventType.focus,
  EventType.blur,
  EventType.error,
  EventType.load,
  EventType.toggle,
];

/// Whether or not an event type should be registered in the capture phase.
bool isCaptureEventType(String eventType) =>
    captureEventTypes.contains(eventType);

/// All event types that are registered early.
///
/// Angular: `EARLY_EVENT_TYPES` (`BUBBLE_EVENT_TYPES.concat(CAPTURE_EVENT_TYPES)`).
const List<String> earlyEventTypes = [
  ...bubbleEventTypes,
  ...captureEventTypes,
];

/// Whether or not an event type is registered in the early contract.
bool isEarlyEventType(String eventType) => earlyEventTypes.contains(eventType);
