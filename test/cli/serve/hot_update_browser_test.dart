// Hot module replacement in a page of `ngx serve` with DDC.
@TestOn('browser')
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:test/test.dart';
import 'package:web/web.dart' as web;

// Dart code cannot touch the window of a page of another origin.
@JS('hotFrame.postMessage')
external void _postToFrame(JSAny message, JSString origin);

String _app({required String label, int step = 1, String style = 'p { color: red; }'}) => '''
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-child',
  template: '<i>{{value()}}</i>',
)
class Child {
  final value = input(0);
}

@Component(
  selector: 'app-root',
  template: '<p>$label {{count()}} <app-child [value]="count()" /></p><button (click)="add()"></button>',
  styles: ['$style'],
  imports: [Child],
)
class App {
  final count = signal(0);
  void add() => count.update((n) => n + $step);
}
''';

void main() {
  test('DDC: templates and styles change in place, other code reloads the page', () async {
    final channel = spawnHybridUri('hot_update_server.dart');
    final answers = StreamIterator(channel.stream);
    Future<Object?> send(String content) async {
      channel.sink.add(['lib/app.dart', content]);
      expect(await answers.moveNext(), isTrue);
      return answers.current;
    }

    final states = StreamController<Map<String, Object?>>.broadcast();
    final listener = (web.MessageEvent event) {
      final data = event.data;
      if (!data.isA<JSString>()) return;
      final text = (data as JSString).toDart;
      if (text.startsWith('hot:')) states.add((jsonDecode(text.substring(4)) as Map).cast());
    }.toJS;
    web.window.addEventListener('message', listener);
    addTearDown(() => web.window.removeEventListener('message', listener));

    final port = (await send(_app(label: 'one')))! as num;
    final frame = web.document.createElement('iframe') as web.HTMLIFrameElement
      ..name = 'hotFrame'
      ..src = 'http://127.0.0.1:${port.toInt()}/';
    web.document.body!.append(frame);
    addTearDown(() => frame.remove());

    /// The page that shows [text].
    Future<Object?> page(String text) async {
      Object? last;
      try {
        final state = await states.stream.firstWhere((s) {
          last = s;
          return s['text'] == text;
        }).timeout(const Duration(minutes: 1));
        return state['page'];
      } on TimeoutException {
        fail('The page does not show "$text" but $last');
      }
    }

    void click() => _postToFrame('click'.toJS, '*'.toJS);

    final first = await page('one 0 0');
    click();
    await page('one 1 1');

    expect(await send(_app(label: 'two')), '[]');
    expect(await page('two 1 1'), first, reason: 'the state is kept');
    click();
    await page('two 2 2');
    // Once more, from the version that replaced the first one.
    expect(await send(_app(label: 'three', style: 'p { color: blue; }')), '[]');
    expect(await page('three 2 2'), first);

    expect(await send(_app(label: 'three', style: 'p { color: blue; }', step: 5)), '[]');
    final second = await page('three 0 0');
    expect(second, isNot(first), reason: 'the class changed: the page is loaded again');
    click();
    await page('three 5 5');
    expect(await send(_app(label: 'four', step: 5)), '[]');
    expect(await page('four 5 5'), second);
  });
}
