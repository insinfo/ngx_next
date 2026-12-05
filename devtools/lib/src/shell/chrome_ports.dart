// Chrome implementations of the shell abstractions plus the panel-side
// ChromeMessageBus (port of shell-browser/src/app/chrome-message-bus.ts).
import 'dart:js_interop';

import 'package:ngx_next/devtools_protocol.dart';

import 'chrome.dart';
import 'tab_manager.dart';

/// [ExtPort] over a `chrome.runtime.Port`; messages stay raw JS objects.
class ChromeExtPort implements ExtPort {
  ChromeExtPort(this.port);

  final ChromePort port;

  @override
  String get name => port.name;

  @override
  int? get senderTabId => port.sender?.tab?.id;

  @override
  int? get senderFrameId => port.sender?.frameId;

  @override
  String? get senderUrl => port.sender?.url;

  @override
  void postMessage(Object? message) => port.postMessage(message as JSAny?);

  @override
  void Function() onMessage(void Function(Object? message) listener) {
    final fn = ((JSAny? message) => listener(message)).toJS;
    port.onMessage.addListener(fn);
    return () => port.onMessage.removeListener(fn);
  }

  @override
  void onDisconnect(void Function() listener) => port.onDisconnect.addListener((() => listener()).toJS);
}

/// [WireCodec] over JS message objects.
class JsWireCodec implements WireCodec {
  const JsWireCodec();

  @override
  String? topicOf(Object? message) => wireTopic(message as JSAny?);

  @override
  List<Object?> argsOf(Object? message) => messageArgs(wireArgs(message as JSAny?).dartify());

  @override
  Object message(String topic, List<Object?> args) => devtoolsMessage(topic, args.jsify());
}


/// The panel's end of the DevTools channel: a port to the background
/// named after the inspected tab id. Arguments are converted to Dart
/// (JSON-like maps/lists) on receipt and back to JS on emit.
class ChromeMessageBus extends MessageBus {
  ChromeMessageBus(this.port) {
    port.onDisconnect.addListener((() => _disconnected = true).toJS);
  }

  final ChromePort port;
  bool _disconnected = false;
  final List<JSFunction> _listeners = [];

  /// Subscribes to every topic.
  void Function() onAny(AnyTopicCallback cb) {
    final fn = ((JSAny? msg) {
      final topic = wireTopic(msg);
      if (topic != null) cb(topic, messageArgs(wireArgs(msg).dartify()));
    }).toJS;
    port.onMessage.addListener(fn);
    _listeners.add(fn);
    return () {
      _listeners.remove(fn);
      port.onMessage.removeListener(fn);
    };
  }

  @override
  void Function() on(String topic, TopicCallback cb) => onAny((t, args) {
        if (t == topic) cb(args);
      });

  @override
  void once(String topic, TopicCallback cb) {
    late void Function() off;
    off = onAny((t, args) {
      if (t != topic) return;
      off();
      cb(args);
    });
  }

  @override
  bool emit(String topic, [List<Object?>? args]) {
    if (_disconnected) return false;
    port.postMessage(devtoolsMessage(topic, (args ?? const []).jsify()));
    return true;
  }

  @override
  void destroy() {
    for (final l in _listeners) {
      port.onMessage.removeListener(l);
    }
    _listeners.clear();
  }
}
