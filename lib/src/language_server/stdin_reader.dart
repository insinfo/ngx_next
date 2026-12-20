// Standard input read on an isolate of its own.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

/// The bytes of [stdin], read by a helper isolate.
///
/// On Windows `dart:io` reads a pipe one write at a time, and starts the next
/// read only when the isolate has processed the previous one. While a request
/// blocks the isolate, the messages behind it (a request, then its
/// `$/cancelRequest`) therefore do not accumulate in a single chunk as on
/// POSIX: the request would run before its cancellation is read. The helper
/// isolate keeps reading meanwhile, so that every message received is already
/// in the event queue, ahead of the timer that dispatches the next request
/// (see `JsonRpcConnection`).
Stream<List<int>> backgroundStdin() {
  final port = ReceivePort();
  Isolate? reader;
  var cancelled = false;
  late final StreamController<List<int>> controller;
  controller = StreamController<List<int>>(
    onListen: () async {
      port.listen((message) {
        if (message is List<int>) {
          controller.add(message);
        } else if (message is String) {
          controller.addError(StdinException(message));
        } else {
          port.close();
          controller.close();
        }
      });
      try {
        final isolate = await Isolate.spawn(_readStdin, port.sendPort, debugName: 'stdin');
        reader = isolate;
        if (cancelled) isolate.kill(priority: Isolate.immediate);
      } on IsolateSpawnException catch (e, st) {
        controller.addError(e, st);
        port.close();
        await controller.close();
      }
    },
    onCancel: () {
      cancelled = true;
      port.close();
      reader?.kill(priority: Isolate.immediate);
    },
  );
  return controller.stream;
}

/// Sends the chunks of stdin, the messages of its errors, and null at its end.
void _readStdin(SendPort port) {
  stdin.listen(port.send, onError: (Object e) => port.send('$e'), onDone: () => port.send(null));
}
