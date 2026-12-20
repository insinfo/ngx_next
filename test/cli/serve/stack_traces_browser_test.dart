// The stack traces that an application served by `ngx serve` prints.
@TestOn('browser')
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  test('DDC: they are of the Dart sources', () async {
    final stacks = StreamController<List<String>>();
    final listener = (web.MessageEvent event) {
      final data = event.data;
      if (!data.isA<JSString>()) return;
      final text = (data as JSString).toDart;
      if (text.startsWith('stack:')) stacks.add(text.substring('stack:'.length).trim().split('\n'));
    }.toJS;
    web.window.addEventListener('message', listener);
    addTearDown(() => web.window.removeEventListener('message', listener));

    final channel = spawnHybridUri('stack_traces_server.dart');
    final port = (await channel.stream.first)! as num;
    final frame = web.document.createElement('iframe') as web.HTMLIFrameElement
      ..src = 'http://127.0.0.1:${port.toInt()}/';
    web.document.body!.append(frame);
    addTearDown(() => frame.remove());

    final received = StreamIterator(stacks.stream.timeout(const Duration(minutes: 1)));
    addTearDown(received.cancel);
    expect(await received.moveNext(), isTrue);
    final first = received.current;
    final thrower = first.indexWhere((l) => l.startsWith('package:stack_app/fail.dart 2:'));
    expect(thrower, isNonNegative, reason: '$first');
    expect(first[thrower + 1], matches(RegExp(r'web/main\.dart 16:\d+\s+postStack')));
    expect(first[thrower + 2], matches(RegExp(r'web/main\.dart 9:\d+\s+main')));
    expect(first.join('\n'), isNot(contains('.js ')), reason: 'the frames of the loader are left out');

    // Then those of the SDK too, once its source map is loaded.
    for (var i = 0; received.current.any((l) => l.startsWith('dart:sdk_internal')); i++) {
      if (i == 100) fail('The frames of the SDK are not mapped:\n${received.current.join('\n')}');
      expect(await received.moveNext(), isTrue);
    }
    expect(received.current.first, matches(RegExp(r'^dart:\S+\.dart \d+:\d+\s')));
  });
}
