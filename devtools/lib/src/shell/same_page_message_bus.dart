// Port of shell-browser/src/app/same-page-message-bus.ts for the content
// script. Arguments are kept as raw JS values: the content script only
// relays them between the page and the background port.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'chrome.dart';

/// 'init' until the backend is ready, then 'waiting' (only
/// `enableFrameConnection` goes through) until the panel enables this frame.
enum BusStatus { init, waiting, ready }

typedef RawTopicCallback = void Function(JSAny? args);
typedef RawAnyCallback = void Function(String topic, JSAny? args);

class SamePageMessageBus {
  SamePageMessageBus(this.debugName, this.source, this.destination);

  final String debugName;
  final String source;
  final String destination;
  BusStatus status = BusStatus.init;
  final List<JSFunction> _listeners = [];

  /// `e.data` of a window message sent by [destination] in this window, or null.
  JSObject? _accept(web.MessageEvent e) {
    final data = e.data;
    if (data == null || !data.typeofEquals('object')) return null;
    final o = data as JSObject;
    _updateStatus(wireTopic(o));
    if (!_fromThisWindow(e)) return null;
    final src = o['source'];
    if (src == null || !src.typeofEquals('string') || (src as JSString).toDart != destination) return null;
    if (wireTopic(o) == null) return null;
    return o;
  }

  static bool _fromThisWindow(web.MessageEvent e) {
    final src = e.source;
    return src != null && (src as JSAny).strictEquals(web.window).toDart;
  }

  void Function() _listen(void Function(web.MessageEvent) cb) {
    final fn = ((web.MessageEvent e) => cb(e)).toJS;
    web.window.addEventListener('message', fn);
    _listeners.add(fn);
    return () {
      _listeners.remove(fn);
      web.window.removeEventListener('message', fn);
    };
  }

  void Function() onAny(RawAnyCallback cb) => _listen((e) {
        final o = _accept(e);
        if (o != null) cb(wireTopic(o)!, wireArgs(o));
      });

  void Function() on(String topic, RawTopicCallback cb) => _listen((e) {
        final o = _accept(e);
        if (o != null && wireTopic(o) == topic) cb(wireArgs(o));
      });

  void once(String topic, RawTopicCallback cb) {
    late JSFunction fn;
    fn = ((web.MessageEvent e) {
      final data = e.data;
      if (!_fromThisWindow(e) || data == null || !data.typeofEquals('object')) return;
      final o = data as JSObject;
      final src = o['source'];
      if (src == null || !src.typeofEquals('string') || (src as JSString).toDart != destination) return;
      if (wireTopic(o) == topic) cb(wireArgs(o));
      web.window.removeEventListener('message', fn);
    }).toJS;
    web.window.addEventListener('message', fn);
  }

  bool emit(String topic, [JSAny? args]) {
    if (status == BusStatus.waiting && topic != 'enableFrameConnection') return false;
    web.window.postMessage(devtoolsMessage(topic, args, source: source), '*'.toJS);
    return true;
  }

  void destroy() {
    for (final l in _listeners) {
      web.window.removeEventListener('message', l);
    }
    _listeners.clear();
  }

  void _updateStatus(String? topic) {
    if (topic == 'enableFrameConnection') {
      status = BusStatus.ready;
    } else if (topic == 'backendReady') {
      status = BusStatus.waiting;
    }
  }
}
