// Shared helpers for the browser event-dispatch tests (port of the helpers
// of angular/packages/core/primitives/event-dispatch/test/*.ts, with a tiny
// method spy in place of jasmine's `spyOn`). Browser-only.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:test/test.dart';
import 'package:web/web.dart' as web;

/// Replaces `document.body` content (Angular: `safeElement.setInnerHtml`).
void setBodyHtml(String content) {
  web.document.body!.innerHTML = content.toJS;
}

web.HTMLElement getRequiredElementById(String id) {
  final element = web.document.getElementById(id);
  expect(element, isNotNull, reason: id);
  return element! as web.HTMLElement;
}

/// Records the calls of a JS method patched on a single object instance.
final class MethodSpy {
  MethodSpy._(this._target, this._name);

  final JSObject _target;
  final String _name;

  /// The arguments of every call.
  final List<List<JSAny?>> calls = <List<JSAny?>>[];

  int get callCount => calls.length;

  void reset() => calls.clear();

  /// Removes the patch (the prototype method becomes visible again).
  void restore() {
    try {
      _target.delete(_name.toJS);
    } catch (_) {
      // The property may have been redefined as non-configurable (event
      // replay patching); the object is discarded after the test anyway.
    }
  }
}

/// Patches `target[name]` with a spy that records its arguments and, if
/// [callThrough], forwards to the original method. [arity] is the number of
/// arguments forwarded (0..3). The spy is removed at the end of the test.
MethodSpy spyOnMethod(
  JSObject target,
  String name, {
  int arity = 3,
  bool callThrough = false,
}) {
  final spy = MethodSpy._(target, name);
  final original = target.getProperty<JSFunction>(name.toJS);
  JSAny? forward(List<JSAny?> args) {
    spy.calls.add(args);
    if (!callThrough) return null;
    return original.callMethodVarArgs<JSAny?>('call'.toJS, [target, ...args]);
  }

  final JSFunction replacement;
  switch (arity) {
    case 0:
      replacement = (() => forward(const [])).toJS;
    case 1:
      replacement = ((JSAny? a) => forward([a])).toJS;
    case 2:
      replacement = ((JSAny? a, JSAny? b) => forward([a, b])).toJS;
    default:
      replacement = ((JSAny? a, JSAny? b, JSAny? c) => forward([a, b, c])).toJS;
  }
  target.setProperty(name.toJS, replacement);
  addTearDown(spy.restore);
  return spy;
}

/// `Object.defineProperty(target, property, {value})`.
void defineProperty(JSObject target, String property, JSAny? value) {
  final descriptor = JSObject()..['value'] = value;
  (globalContext['Object'] as JSObject).callMethod<JSAny?>(
    'defineProperty'.toJS,
    target,
    property.toJS,
    descriptor,
  );
}

/// A dispatched mouse event and the spy on its `preventDefault`.
typedef DispatchedEvent<T extends web.Event> = ({
  T event,
  MethodSpy preventDefault
});

DispatchedEvent<web.MouseEvent> dispatchMouseEvent(
  web.Element target, {
  String type = 'click',
  bool ctrlKey = false,
  bool altKey = false,
  bool shiftKey = false,
  bool metaKey = false,
  web.Element? relatedTarget,
}) {
  final event = web.MouseEvent(
    type,
    web.MouseEventInit(
      bubbles: true,
      cancelable: true,
      view: web.window,
      ctrlKey: ctrlKey,
      altKey: altKey,
      shiftKey: shiftKey,
      metaKey: metaKey,
      relatedTarget: relatedTarget,
    ),
  );
  final preventDefault = spyOnMethod(
    event,
    'preventDefault',
    arity: 0,
    callThrough: true,
  );
  target.dispatchEvent(event);
  return (event: event, preventDefault: preventDefault);
}

DispatchedEvent<web.KeyboardEvent> dispatchKeyboardEvent(
  web.Element target, {
  String type = 'keydown',
  String key = '',
  int location = 0,
  bool ctrlKey = false,
  bool altKey = false,
  bool shiftKey = false,
  bool metaKey = false,
}) {
  final event = web.KeyboardEvent(
    type,
    web.KeyboardEventInit(
      bubbles: true,
      cancelable: true,
      view: web.window,
      key: key,
      location: location,
      ctrlKey: ctrlKey,
      altKey: altKey,
      shiftKey: shiftKey,
      metaKey: metaKey,
    ),
  );
  final preventDefault = spyOnMethod(
    event,
    'preventDefault',
    arity: 0,
    callThrough: true,
  );
  target.dispatchEvent(event);
  return (event: event, preventDefault: preventDefault);
}

web.MouseEvent createClickEvent() => web.MouseEvent(
      'click',
      web.MouseEventInit(bubbles: true, cancelable: true),
    );
