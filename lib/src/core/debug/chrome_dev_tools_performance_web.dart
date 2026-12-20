// The performance panel of the browser.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

final JSObject _console = globalContext.getProperty<JSObject>('console'.toJS);

/// Whether the extension of the Angular DevTools is installed.
bool devToolsConnected() => globalContext.getProperty<JSAny?>('__NG_DEVTOOLS_CONNECTED__'.toJS).isTruthy.toDart;

/// Adds a mark, or the entry from the mark [start] until now, to the recorded
/// profile (the extended `console.timeStamp` of Chrome).
void timeStamp(String label, {String? start, String? trackName, String? color, Map<String, String>? detail}) {
  if (start == null) {
    _console.callMethod<JSAny?>('timeStamp'.toJS, label.toJS);
    return;
  }
  _console.callMethodVarArgs<JSAny?>('timeStamp'.toJS, [
    label.toJS,
    start.toJS,
    null, // until now
    trackName?.toJS,
    null, // no track group
    color?.toJS,
    detail.jsify(),
  ]);
}
