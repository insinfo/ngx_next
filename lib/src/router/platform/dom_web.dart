// Browser implementation of the DOM helpers used by RouterLink.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/render/renderer.dart' show DomEvent;

/// `MouseEvent.button` of [event] (0 when not a mouse event).
// TODO(core): add `button` to DomEvent so this helper can go away.
int mouseButtonOf(DomEvent event) {
  final native = event.native as web.Event;
  return native.isA<web.MouseEvent>() ? (native as web.MouseEvent).button : 0;
}

/// Whether a custom element registered for [tagName] observes the `href`
/// attribute (`customElements.get(tagName)?.observedAttributes`).
bool customElementObservesHref(String tagName) {
  final ctor = web.window.customElements.get(tagName);
  if (ctor == null) return false;
  final observed = (ctor as JSObject).getProperty<JSAny?>('observedAttributes'.toJS);
  if (observed == null || !observed.isA<JSArray<JSAny?>>()) return false;
  for (final a in (observed as JSArray<JSAny?>).toDart) {
    if (a != null && a.isA<JSString>() && (a as JSString).toDart == 'href') return true;
  }
  return false;
}

/// `document.startViewTransition(update)`: returns the `ViewTransition`, or
/// null when the API is not available. Rejections of the transition promises
/// are passed to [onError].
Object? startViewTransition(Object document, Future<void> Function() update, void Function(Object error) onError) {
  final jsDocument = document as JSObject;
  if (!jsDocument.has('startViewTransition')) return null;
  final transition = jsDocument.callMethod<JSObject>('startViewTransition'.toJS, (() => update().toJS).toJS);
  for (final name in const ['updateCallbackDone', 'ready', 'finished']) {
    final promise = transition.getProperty<JSPromise<JSAny?>?>(name.toJS);
    promise?.toDart.then((_) {}, onError: (Object e) => onError(e));
  }
  return transition;
}

/// Completes after the next macrotask (`setTimeout`) or animation frame,
/// whichever comes first.
Future<void> nextTaskOrAnimationFrame() {
  final completer = Completer<void>();
  void resolve() {
    if (!completer.isCompleted) completer.complete();
  }

  Timer.run(resolve);
  web.window.requestAnimationFrame(((JSNumber _) => resolve()).toJS);
  return completer.future;
}
