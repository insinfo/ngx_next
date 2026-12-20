// Browser half of `async_stack_tagging.dart`.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'async_stack_tagging.dart';

@JS('console')
external JSObject get _console;

extension type _ConsoleTask._(JSObject _) implements JSObject {
  external void run(JSFunction f);
}

/// `console.createTask`, or null in the browsers without it.
ConsoleTaskRunner Function(String name)? consoleCreateTask() {
  if (!_console.has('createTask')) return null;
  return (name) {
    final task = _console.callMethod<_ConsoleTask>('createTask'.toJS, name.toJS);
    return (f) => task.run(f.toJS);
  };
}
