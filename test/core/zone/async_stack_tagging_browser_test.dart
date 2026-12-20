@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/core.dart';
import 'package:test/test.dart';

@JS('console')
external JSObject get _console;

void main() {
  test('NgZone links its callbacks with console.createTask', () async {
    final original = _console['createTask'];
    final names = <String>[];
    var runs = 0;
    _console['createTask'] = ((JSString name) {
      names.add(name.toDart);
      final task = JSObject();
      task['run'] = ((JSFunction f) {
        runs++;
        f.callAsFunction();
      }).toJS;
      return task;
    }).toJS;
    addTearDown(() => _console['createTask'] = original);

    final zone = NgZone();
    final done = Completer<void>();
    zone.run(() => Timer(Duration.zero, done.complete));
    await done.future;
    expect(names, contains('Zone - callback'));
    expect(runs, isPositive);
  });

  test('NgZone works with the console of the browser', () async {
    final zone = NgZone();
    final errors = <Object>[];
    zone.onError.listen(errors.add);
    final error = StateError('in a timer');
    final done = Completer<int>();
    zone.run(() {
      Timer(Duration.zero, () => throw error);
      Timer(Duration.zero, () async {
        await null;
        done.complete(1);
      });
    });
    expect(await done.future, 1);
    expect(errors, hasLength(1));
  });
}
