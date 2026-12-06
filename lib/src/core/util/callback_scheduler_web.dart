// Browser half of `scheduleCallbackWithRafRace`: `requestAnimationFrame`.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Requests an animation frame running [callback]; returns a function
/// cancelling it, or null when the global scope has no
/// `requestAnimationFrame` (e.g. a worker).
void Function()? requestFrame(void Function() callback) {
  if (!globalContext.has('requestAnimationFrame')) return null;
  final id = web.window.requestAnimationFrame(((JSNumber _) => callback()).toJS);
  return () => web.window.cancelAnimationFrame(id);
}
