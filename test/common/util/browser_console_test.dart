// In the browser, framework errors and warnings go to `console.error` /
// `console.warn` (Angular's ErrorHandler and dev-mode diagnostics), not to
// `print` (which dart2js and dart2wasm send to `console.log`): otherwise
// errors do not show as errors in the DevTools, and test harnesses that
// watch console errors miss them. Found by the e2e harness, which has to
// scan `console.log` for "ERROR".
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/common/util/console.dart';
import 'package:test/test.dart';

@JS('console')
external JSObject get _console;

/// JS `Function(param, body)`.
@JS('Function')
external JSFunction _function(JSString param, JSString body);

/// A JS function passing all its arguments, as one string, to [record].
JSFunction _recorder(void Function(String) record) =>
    _function('record'.toJS, 'return function(...a) { record(a.map(String).join(" ")); };'.toJS)
        .callAsFunction(null, ((JSString s) => record(s.toDart)).toJS)! as JSFunction;

extension on JSObject {
  external JSFunction? get error;
  external set error(JSFunction? f);
  external JSFunction? get warn;
  external set warn(JSFunction? f);
}

/// Records the calls of `console.error` and `console.warn` while [body]
/// runs.
Map<String, List<String>> captureConsole(void Function() body) {
  final calls = <String, List<String>>{'error': [], 'warn': []};
  final error = _console.error;
  final warn = _console.warn;
  _console.error = _recorder(calls['error']!.add);
  _console.warn = _recorder(calls['warn']!.add);
  try {
    body();
  } finally {
    _console.error = error;
    _console.warn = warn;
  }
  return calls;
}

void main() {
  test('consoleError and consoleWarn use the browser console', () {
    final calls = captureConsole(() {
      consoleError('an error');
      consoleWarn('a warning');
    });
    expect(calls['error'], ['an error']);
    expect(calls['warn'], ['a warning']);
  });

  test('the default ErrorHandler reports errors with console.error', () {
    final calls = captureConsole(() => const ErrorHandler().handleError(StateError('boom')));
    expect(calls['error'], [contains('boom')]);
  },
      // Known bug: ErrorHandler.handleError (lib/src/core/view/view.dart)
      // still calls `print`; Angular's does `console.error('ERROR', error)`.
      tags: ['known-bug']);
}
