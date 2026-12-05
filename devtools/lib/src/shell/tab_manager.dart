// Port of angular/devtools/projects/shell-browser/src/app/tab_manager.ts.
//
// Runs in the background service worker. Connects, per inspected tab, the
// DevTools panel port with the content-script port of every frame, and only
// relays messages for the frame the panel enabled (`enableFrameConnection`).
//
// Ports and messages are abstracted ([ExtPort], [WireCodec]) so the logic
// runs on the VM in tests; the Chrome implementation passes the raw JS
// message objects through without converting them.
import 'dart:async';

/// A `chrome.runtime.Port`.
abstract class ExtPort {
  String get name;

  /// `sender.tab.id`, `sender.frameId` and `sender.url`.
  int? get senderTabId;
  int? get senderFrameId;
  String? get senderUrl;

  void postMessage(Object? message);

  /// Adds a message listener; returns its remover.
  void Function() onMessage(void Function(Object? message) listener);

  void onDisconnect(void Function() listener);
}

/// Reads and builds wire messages (`{topic, args}`).
abstract class WireCodec {
  String? topicOf(Object? message);
  List<Object?> argsOf(Object? message);
  Object message(String topic, List<Object?> args);
}

/// The content script of one frame.
class ContentScriptConnection {
  ContentScriptConnection({this.port, this.enabled = false, this.frameId = -1});

  ExtPort? port;
  bool enabled;
  int frameId;
  Future<void>? backendReady;
}

/// The DevTools panel of one tab plus its frames' content scripts.
class DevToolsConnection {
  ExtPort? devtools;
  final Map<int, ContentScriptConnection> contentScripts = {};
}

bool _isNumeric(String s) => int.tryParse(s)?.toString() == s;

class TabManager {
  TabManager(this.tabs, {required this.extensionUrl, required this.codec, void Function(String)? log})
      : _log = log ?? ((_) {});

  /// Open connections by tab id.
  final Map<int, DevToolsConnection> tabs;

  /// `chrome.runtime.getURL('')`: ports from extension pages are panels.
  final String extensionUrl;
  final WireCodec codec;
  final void Function(String) _log;

  /// `runtime.onConnect` handler.
  void handleConnect(ExtPort port) {
    final isFromExtension = port.senderUrl?.startsWith(extensionUrl) ?? false;
    if (_isNumeric(port.name) && isFromExtension) {
      _registerDevToolsForTab(port);
      return;
    }
    if (port.senderTabId == null || port.senderFrameId == null) {
      _log('Received a connection from an unknown sender: ${port.name}');
      return;
    }
    _registerContentScriptForTab(port);
  }

  DevToolsConnection _ensureTabExists(int tabId) => tabs[tabId] ??= DevToolsConnection();

  void _registerDevToolsForTab(ExtPort port) {
    final tabId = int.parse(port.name);
    final tab = _ensureTabExists(tabId);
    tab.devtools = port;
    port.onDisconnect(() {
      tab.devtools = null;
      for (final connection in tab.contentScripts.values) {
        connection.port?.postMessage(codec.message('devtoolsShutdown', const []));
        connection.enabled = false;
      }
    });
    for (final entry in tab.contentScripts.entries) {
      final connection = entry.value;
      connection.backendReady!.then((_) {
        final csPort = connection.port;
        final devtools = tab.devtools;
        if (csPort == null) {
          throw StateError('Expected Content to have already connected before the backendReady event on the same page.');
        }
        if (devtools == null) return;
        _doublePipe(devtools, connection);
        devtools.postMessage(codec.message('contentScriptConnected', [entry.key, csPort.name, csPort.senderUrl]));
      });
    }
  }

  void _registerContentScriptForTab(ExtPort port) {
    final frameId = port.senderFrameId!;
    final tabId = port.senderTabId!;
    final tab = _ensureTabExists(tabId);
    final contentScript = tab.contentScripts[frameId] ??= ContentScriptConnection();
    contentScript
      ..port = port
      ..frameId = frameId;
    port.onDisconnect(() {
      tab.contentScripts.remove(frameId);
      if (tab.contentScripts.isEmpty) tabs.remove(tabId);
    });
    final ready = Completer<void>();
    contentScript.backendReady = ready.future;
    late void Function() removeListener;
    removeListener = port.onMessage((message) {
      if (codec.topicOf(message) != 'backendReady') return;
      if (!ready.isCompleted) ready.complete();
      final devtools = tab.devtools;
      if (devtools != null) {
        _doublePipe(devtools, contentScript);
        devtools.postMessage(codec.message('contentScriptConnected', [frameId, port.name, port.senderUrl]));
      }
      removeListener();
    });
    port.onDisconnect(() => removeListener());
  }

  void _doublePipe(ExtPort devtoolsPort, ContentScriptConnection connection) {
    final contentScriptPort = connection.port;
    if (contentScriptPort == null) throw StateError('Content script port is equal to null');
    _log('Creating two-way communication channel ${DateTime.now().millisecondsSinceEpoch}');

    final removeDevtoolsListener = devtoolsPort.onMessage((message) {
      if (codec.topicOf(message) == 'enableFrameConnection') {
        final args = codec.argsOf(message);
        if (args.length != 2) throw ArgumentError('Expected two arguments for enableFrameConnection');
        final frameId = (args[0] as num).toInt();
        final tabId = (args[1] as num).toInt();
        if (frameId == connection.frameId) {
          final tab = tabs[tabId];
          if (tab == null) throw StateError('Expected tab to be registered with tabId $tabId');
          for (final cs in tab.contentScripts.values) {
            cs.enabled = false;
          }
          connection.enabled = true;
          devtoolsPort.postMessage(codec.message('frameConnected', [connection.frameId]));
        }
      }
      if (!connection.enabled) return;
      contentScriptPort.postMessage(message);
    });

    final removeContentScriptListener = contentScriptPort.onMessage((message) {
      if (!connection.enabled) return;
      devtoolsPort.postMessage(message);
    });

    contentScriptPort.onDisconnect(() {
      removeDevtoolsListener();
      devtoolsPort.postMessage(
          codec.message('contentScriptDisconnected', [connection.frameId, connection.port?.name]));
      removeContentScriptListener();
    });
  }
}
