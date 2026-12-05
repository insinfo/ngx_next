// Content script (port of shell-browser/src/app/content-script.ts).
//
// The ngx DevTools backend is compiled into the inspected app (dev mode),
// so unlike Angular DevTools nothing is injected: this script relays the
// background port <-> window.postMessage and performs the handshake.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_devtools/src/shell/chrome.dart';
import 'package:ngx_devtools/src/shell/same_page_message_bus.dart';
import 'package:ngx_next/devtools_protocol.dart' show backendUri, contentScriptUri, detectAngularScriptUri;
import 'package:web/web.dart' as web;

const _heartbeatInterval = Duration(seconds: 20); // Keep below 30s.

void main() {
  final href = web.window.location.href;
  var backgroundDisconnected = false;
  var backendInitialized = false;

  final title = web.document.title;
  final port = chrome.runtime.connect(ConnectInfo(name: title.isNotEmpty ? title : href));
  final heartbeat = Timer.periodic(_heartbeatInterval, (_) => port.postMessage('__NG_DEVTOOLS_BEAT'.toJS));

  final detectBus =
      SamePageMessageBus('[ContentScript=>DetectAngular]', contentScriptUri(href), detectAngularScriptUri(href));
  final localBus = SamePageMessageBus('[ContentScript=>BackEnd]', contentScriptUri(href), backendUri(href));
  late JSFunction proxyToExtension;

  void handleDisconnect() {
    localBus.emit('shutdown');
    localBus.destroy();
    detectBus.destroy();
    heartbeat.cancel();
    backgroundDisconnected = true;
    web.window.removeEventListener('message', proxyToExtension);
  }

  void attemptBackendHandshake() {
    if (backendInitialized) return;
    web.console.log('Attempting handshake with backend ${DateTime.now()}'.toJS);
    void retry() {
      if (backendInitialized || backgroundDisconnected) return;
      localBus.emit('handshake');
      Timer(const Duration(milliseconds: 500), retry);
    }

    retry();
  }

  port.onDisconnect.addListener((() => handleDisconnect()).toJS);

  detectBus.on('detectAngular', (args) {
    final detection = args is JSArray && args.length > 0 ? args[0] : null;
    if (detection == null || !detection.typeofEquals('object')) return;
    final d = detection as JSObject;
    if (d['isAngularDevTools']?.dartify() != true) return;
    if (d['isAngular']?.dartify() != true) return;
    if (web.document.contentType != 'text/html') return;
    chrome.runtime.sendMessage(d);
    detectBus.emit('backendInstalled', [d].toJS);
    // Only ngx_next apps carry the backend; a plain Angular app (or a
    // production ngx build) would never answer the handshake.
    if (d['ngxBackend']?.dartify() == true) attemptBackendHandshake();
  });

  // Background port -> page.
  port.onMessage.addListener(((JSAny? message) {
    final topic = wireTopic(message);
    if (topic != null) localBus.emit(topic, wireArgs(message));
  }).toJS);

  // Page -> background port.
  localBus.onAny((topic, args) => port.postMessage(devtoolsMessage(topic, args)));
  localBus.on('backendReady', (_) => backendInitialized = true);

  proxyToExtension = ((web.MessageEvent event) {
    final data = event.data;
    final fromWindow = event.source != null && (event.source as JSAny).strictEquals(web.window).toDart;
    if (!fromWindow || data == null || !data.typeofEquals('object')) return;
    if ((data as JSObject)['__NG_DEVTOOLS_EVENT__']?.dartify() != true) return;
    try {
      chrome.runtime.sendMessage(data);
    } catch (e) {
      if ('$e'.contains('Extension context invalidated.')) {
        web.console.error(
            'Angular DevTools: Disconnecting content script due to invalid extension context. Please reload the page.'
                .toJS);
        web.window.removeEventListener('message', proxyToExtension);
      }
      rethrow;
    }
  }).toJS;
  web.window.addEventListener('message', proxyToExtension);
}
