import 'dart:async';
import 'dart:convert';

import 'package:ngx_next/src/language_server/json_rpc.dart';
import 'package:test/test.dart';

List<int> frame(String body) {
  final bytes = utf8.encode(body);
  return [...ascii.encode('Content-Length: ${bytes.length}\r\n\r\n'), ...bytes];
}

void main() {
  group('MessageFramer', () {
    late List<String> messages;
    late List<String> errors;
    late MessageFramer framer;

    setUp(() {
      messages = [];
      errors = [];
      framer = MessageFramer(messages.add, errors.add);
    });

    test('decodes several messages in one chunk', () {
      framer.add([...frame('{"a":1}'), ...frame('{"b":2}')]);
      expect(messages, ['{"a":1}', '{"b":2}']);
      expect(errors, isEmpty);
    });

    test('decodes a message split byte by byte, multi-byte UTF-8 included', () {
      // Content-Length counts bytes: é is 2 bytes, 😀 is 4 (and 2 UTF-16 units).
      final bytes = frame('{"text":"é😀"}');
      for (final b in bytes) {
        framer.add([b]);
      }
      expect(messages, ['{"text":"é😀"}']);
    });

    test('accepts Content-Type and header names in any case', () {
      final body = utf8.encode('{"x":true}');
      framer.add([
        ...ascii.encode('content-type: application/vscode-jsonrpc; charset=utf-8\r\n'),
        ...ascii.encode('CONTENT-LENGTH: ${body.length}\r\n\r\n'),
        ...body,
      ]);
      expect(messages, ['{"x":true}']);
    });

    test('reports a missing Content-Length and resynchronizes', () {
      framer.add([...ascii.encode('X-Foo: 1\r\n\r\n'), ...frame('{"ok":1}')]);
      expect(errors, hasLength(1));
      expect(messages, ['{"ok":1}']);
    });

    test('rejects non-UTF-8 charsets', () {
      framer.add([...ascii.encode('Content-Length: 2\r\nContent-Type: x; charset=latin1\r\n\r\n'), ...frame('{}')]);
      expect(errors.single, contains('latin1'));
    });

    test('grows its buffer for large messages', () {
      final big = jsonEncode({'s': 'x' * 300000});
      framer.add(frame(big).sublist(0, 1000));
      framer.add(frame(big).sublist(1000));
      expect(messages.single, big);
    });
  });

  test('encodeMessage counts bytes, not characters', () {
    final bytes = encodeMessage({'t': 'é'});
    final text = utf8.decode(bytes);
    expect(text, 'Content-Length: 10\r\n\r\n{"t":"é"}'); // é is 2 bytes
  });

  group('JsonRpcConnection', () {
    late StreamController<List<int>> input;
    late StreamController<List<int>> output;
    late JsonRpcConnection connection;
    late List<Map<String, Object?>> sent;

    setUp(() {
      input = StreamController();
      output = StreamController();
      sent = [];
      final framer = MessageFramer((b) => sent.add(jsonDecode(b) as Map<String, Object?>), (e) => fail(e));
      output.stream.listen(framer.add);
      connection = JsonRpcConnection(input.stream, output.sink)..listen();
    });

    tearDown(() => connection.close());

    /// Waits until [done] holds: a fixed delay races the handlers' timers
    /// when the machine is loaded.
    Future<void> until(bool Function() done) async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!done()) {
        if (DateTime.now().isAfter(deadline)) fail('condition not reached; sent: $sent');
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }

    test('dispatches requests in order and answers each', () async {
      final order = <String>[];
      connection
        ..onNotification('note', (p) => order.add('note'))
        ..onRequest('slow', (p, t) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          order.add('slow');
          return 1;
        })
        ..onRequest('fast', (p, t) {
          order.add('fast');
          return 2;
        });
      input.add([
        ...frame('{"jsonrpc":"2.0","id":1,"method":"slow"}'),
        ...frame('{"jsonrpc":"2.0","method":"note"}'),
        ...frame('{"jsonrpc":"2.0","id":"two","method":"fast"}'),
      ]);
      await until(() => sent.length == 2);
      expect(order, ['slow', 'note', 'fast']);
      expect(sent.map((m) => (m['id'], m['result'])), [(1, 1), ('two', 2)]);
    });

    test('answers parse errors, unknown methods and handler failures', () async {
      connection.onRequest('boom', (p, t) => throw StateError('kaput'));
      input.add([
        ...frame('{not json'),
        ...frame('{"jsonrpc":"2.0","id":1,"method":"nope"}'),
        ...frame('{"jsonrpc":"2.0","id":2,"method":"boom"}'),
        ...frame('[1,2]'),
      ]);
      await until(() => sent.length == 4);
      // Malformed messages are answered while parsing, before queued requests.
      expect(sent.map((m) => (m['error']! as Map)['code']), [
        ErrorCodes.parseError,
        ErrorCodes.invalidRequest,
        ErrorCodes.methodNotFound,
        ErrorCodes.requestFailed,
      ]);
    });

    test('a cancellation in the same chunk overtakes the queued request', () async {
      var ran = false;
      connection.onRequest('work', (p, t) => ran = true);
      input.add([
        ...frame('{"jsonrpc":"2.0","id":7,"method":"work"}'),
        ...frame(r'{"jsonrpc":"2.0","method":"$/cancelRequest","params":{"id":7}}'),
      ]);
      await until(() => sent.isNotEmpty);
      expect(ran, isFalse);
      expect((sent.single['error']! as Map)['code'], ErrorCodes.requestCancelled);
      expect(sent.single['id'], 7);
    });

    test('a request cancelled while running is answered with RequestCancelled', () async {
      final started = Completer<void>();
      connection.onRequest('long', (p, token) async {
        started.complete();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return token.isCancelled ? 'saw cancel' : 'done';
      });
      input.add(frame('{"jsonrpc":"2.0","id":1,"method":"long"}'));
      await started.future;
      input.add(frame(r'{"jsonrpc":"2.0","method":"$/cancelRequest","params":{"id":1}}'));
      await until(() => sent.isNotEmpty);
      expect((sent.single['error']! as Map)['code'], ErrorCodes.requestCancelled);
    });

    test('server-to-client requests complete with the response, even mid-request', () async {
      connection.onRequest('ask', (p, t) async => await connection.sendRequest('client/question', {'q': 1}));
      input.add(frame('{"jsonrpc":"2.0","id":1,"method":"ask"}'));
      await until(() => sent.isNotEmpty);
      final question = sent.single;
      expect(question['method'], 'client/question');
      input.add(frame(jsonEncode({'jsonrpc': '2.0', 'id': question['id'], 'result': 42})));
      await until(() => sent.length == 2);
      expect(sent.last, {'jsonrpc': '2.0', 'id': 1, 'result': 42});
    });

    test('error responses from the client fail the outgoing request', () async {
      final future = connection.sendRequest('client/thing');
      await until(() => sent.isNotEmpty);
      input.add(frame(jsonEncode({
        'jsonrpc': '2.0',
        'id': sent.single['id'],
        'error': {'code': -1, 'message': 'no'},
      })));
      await expectLater(future, throwsA(isA<ResponseError>().having((e) => e.message, 'message', 'no')));
    });
  });
}
