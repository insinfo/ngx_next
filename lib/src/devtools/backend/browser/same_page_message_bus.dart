// Port of shell-browser/src/app/same-page-message-bus.ts: the in-page side
// of the DevTools channel, over `window.postMessage`.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../../common/util/js_values.dart';
import '../../protocol/message_bus.dart';

/// `init` until the backend is ready, `waiting` (only
/// `enableFrameConnection` passes) until the panel picks this frame, then
/// `ready`.
enum BusStatus { init, waiting, ready }

class SamePageMessageBus extends MessageBus {
  SamePageMessageBus(this.debugName, this.source, this.destination);

  final String debugName;
  final String source;
  final String destination;
  BusStatus status = BusStatus.init;
  final List<JSFunction> _listeners = [];

  static ({String? topic, String? source, List<Object?> args})? _read(web.MessageEvent e) {
    final data = e.data;
    if (data == null || !data.typeofEquals('object')) return null;
    final o = data as JSObject;
    final topic = o['topic'];
    final src = o['source'];
    return (
      topic: topic != null && topic.typeofEquals('string') ? (topic as JSString).toDart : null,
      source: src != null && src.typeofEquals('string') ? (src as JSString).toDart : null,
      args: messageArgs(dartOf(o['args'])),
    );
  }

  bool _fromThisWindow(web.MessageEvent e) {
    final s = e.source;
    return s != null && s.strictEquals(web.window).toDart;
  }

  void _updateStatus(String? topic) {
    if (topic == Topic.enableFrameConnection) {
      status = BusStatus.ready;
    } else if (topic == Topic.backendReady) {
      status = BusStatus.waiting;
    }
  }

  void Function() _listen(void Function(web.MessageEvent e) handler) {
    final fn = ((web.MessageEvent e) => handler(e)).toJS;
    web.window.addEventListener('message', fn);
    _listeners.add(fn);
    return () {
      _listeners.remove(fn);
      web.window.removeEventListener('message', fn);
    };
  }

  void Function() onAny(AnyTopicCallback cb) => _listen((e) {
        final m = _read(e);
        _updateStatus(m?.topic);
        if (m == null || !_fromThisWindow(e) || m.topic == null || m.source != destination) return;
        cb(m.topic!, m.args);
      });

  @override
  void Function() on(String topic, TopicCallback cb) => _listen((e) {
        final m = _read(e);
        _updateStatus(m?.topic);
        if (m == null || !_fromThisWindow(e) || m.source != destination || m.topic == null) return;
        if (m.topic == topic) cb(m.args);
      });

  @override
  void once(String topic, TopicCallback cb) {
    late void Function() off;
    off = _listen((e) {
      final m = _read(e);
      if (m == null || !_fromThisWindow(e) || m.source != destination || m.topic == null) return;
      if (m.topic == topic) cb(m.args);
      off();
    });
  }

  @override
  bool emit(String topic, [List<Object?>? args]) {
    if (status == BusStatus.waiting && topic != Topic.enableFrameConnection) return false;
    web.window.postMessage(
      <String, Object?>{
        'source': source,
        'topic': topic,
        'args': args,
        '__ignore_ng_zone__': true,
        '__NG_DEVTOOLS_EVENT__': true,
      }.jsify(),
      '*'.toJS,
    );
    return true;
  }

  @override
  void destroy() {
    for (final l in _listeners) {
      web.window.removeEventListener('message', l);
    }
    _listeners.clear();
  }
}
