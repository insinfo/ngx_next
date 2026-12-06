// The default console sink in the browser: the console method of the level,
// so errors and warnings show as such in the DevTools (and to test
// harnesses), like Angular's `console.error` / `console.warn`.
import 'dart:js_interop';

import 'package:web/web.dart' as web;

void defaultConsoleSink(String level, String message) {
  switch (level) {
    case 'error':
      web.console.error(message.toJS);
    case 'warn':
      web.console.warn(message.toJS);
    default:
      web.console.log(message.toJS);
  }
}
