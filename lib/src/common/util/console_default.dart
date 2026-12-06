// The default console sink outside the browser. Errors go to stderr, as
// Node's `console.error` (Angular's `ErrorHandler` on the server); warnings
// go to `print`, which tests capture with a zone (Angular's `console.warn`
// spies).
import 'dart:io' show stderr;

void defaultConsoleSink(String level, String message) {
  if (level == 'error') {
    stderr.writeln(message);
  } else {
    // ignore: avoid_print
    print(message);
  }
}
