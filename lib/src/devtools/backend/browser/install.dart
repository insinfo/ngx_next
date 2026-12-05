// Installs the DevTools backend in the inspected page (Angular's
// shell-browser/src/app/backend.ts, compiled into the ngx app instead of
// being injected by the extension: a separate script could not reach the
// app's Dart objects).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../protocol/message_bus.dart';
import '../client_event_subscribers.dart';
import 'browser_host.dart';
import 'same_page_message_bus.dart';

/// Whether dev builds embed the DevTools backend (`-Dngx.devtools=false`
/// opts out, e.g. for the DevTools panel itself).
const bool ngxDevToolsEnabled = bool.fromEnvironment('ngx.devtools', defaultValue: true);

/// Global the ngx DevTools extension uses to detect a debuggable ngx app.
const String ngxDevToolsGlobal = '__ngx_devtools__';

bool _installed = false;
DevToolsBackend? _backend;

/// The running backend (after the extension's handshake), for tests and
/// debugging.
DevToolsBackend? get devToolsBackend => _backend;

/// Installs the backend: advertises the app to the extension and waits for
/// its handshake. Dev mode only; idempotent.
void installDevToolsBackend() {
  if (_installed) return;
  _installed = true;
  globalContext[ngxDevToolsGlobal] = <String, Object?>{'version': ngxDevToolsVersion, 'devMode': true}.jsify();

  final href = web.window.location.href;
  final bus = SamePageMessageBus('[Backend=>ContentScript]', backendUri(href), contentScriptUri(href));
  var initialized = false;
  bus.on(Topic.handshake, (_) {
    if (initialized) return;
    initialized = true;
    late final DevToolsBackend backend;
    final host = BrowserDevToolsHost(directiveIdOf: (d) => backend.manager.getDirectiveId(d));
    backend = _backend = DevToolsBackend(bus, host: host);
    var inspectorRunning = false;
    bus.on(Topic.inspectorStart, (_) => inspectorRunning = true);
    bus.on(Topic.inspectorEnd, (_) => inspectorRunning = false);
    web.document.addEventListener(
      'mousemove',
      ((web.Event _) {
        if (!inspectorRunning) host.removeAllHighlights();
      }).toJS,
    );
    bus.emit(Topic.backendReady);
  });
}
