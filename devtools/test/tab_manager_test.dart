// Port of the scenarios of shell-browser/src/app/tab_manager_spec.ts.
import 'package:ngx_devtools/src/shell/tab_manager.dart';
import 'package:test/test.dart';

class MapCodec implements WireCodec {
  @override
  String? topicOf(Object? m) => m is Map ? m['topic'] as String? : null;

  @override
  List<Object?> argsOf(Object? m) => m is Map ? List<Object?>.of(m['args'] as List? ?? const []) : const [];

  @override
  Object message(String topic, List<Object?> args) => {'topic': topic, 'args': args};
}

class FakePort implements ExtPort {
  FakePort(this.name, {this.senderTabId, this.senderFrameId, this.senderUrl});

  @override
  final String name;
  @override
  final int? senderTabId;
  @override
  final int? senderFrameId;
  @override
  final String? senderUrl;

  final List<Object?> posted = [];
  final List<void Function(Object?)> _listeners = [];
  final List<void Function()> _disconnect = [];

  @override
  void postMessage(Object? message) => posted.add(message);

  @override
  void Function() onMessage(void Function(Object? message) listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  @override
  void onDisconnect(void Function() listener) => _disconnect.add(listener);

  /// Simulates a message arriving on this port.
  void receive(Object? message) {
    for (final l in List.of(_listeners)) {
      l(message);
    }
  }

  void disconnect() {
    for (final l in List.of(_disconnect)) {
      l();
    }
  }

  List<String?> get topics => [for (final m in posted) m is Map ? m['topic'] as String? : null];
}

const extUrl = 'chrome-extension://abc/';
const tabId = 12;

Map<String, Object?> msg(String topic, [List<Object?> args = const []]) => {'topic': topic, 'args': args};

void main() {
  late Map<int, DevToolsConnection> tabs;
  late TabManager manager;

  setUp(() {
    tabs = {};
    manager = TabManager(tabs, extensionUrl: extUrl, codec: MapCodec());
  });

  FakePort devtools() => FakePort('$tabId', senderUrl: '${extUrl}panel.html');
  FakePort contentScript(int frameId) =>
      FakePort('page', senderTabId: tabId, senderFrameId: frameId, senderUrl: 'https://app/$frameId');

  test('registers devtools and content script ports per tab', () {
    manager.handleConnect(devtools());
    manager.handleConnect(contentScript(0));
    expect(tabs[tabId]!.devtools, isNotNull);
    expect(tabs[tabId]!.contentScripts.keys, [0]);
  });

  test('ignores ports from unknown senders', () {
    manager.handleConnect(FakePort('x'));
    expect(tabs, isEmpty);
  });

  test('pipes after backendReady and only for the enabled frame', () async {
    final dt = devtools();
    final cs = contentScript(0);
    manager.handleConnect(dt);
    manager.handleConnect(cs);
    cs.receive(msg('backendReady'));
    expect(dt.topics, ['contentScriptConnected']);
    expect((dt.posted.last as Map)['args'], [0, 'page', 'https://app/0']);

    // Not enabled yet: nothing is relayed.
    dt.receive(msg('queryNgAvailability'));
    expect(cs.posted, isEmpty);

    dt.receive(msg('enableFrameConnection', [0, tabId]));
    expect(dt.topics.last, 'frameConnected');
    expect(cs.topics, ['enableFrameConnection']);

    dt.receive(msg('queryNgAvailability'));
    expect(cs.topics.last, 'queryNgAvailability');
    cs.receive(msg('ngAvailability', [{}]));
    expect(dt.topics.last, 'ngAvailability');
  });

  test('devtools connecting after backendReady gets contentScriptConnected', () async {
    final cs = contentScript(3);
    manager.handleConnect(cs);
    cs.receive(msg('backendReady'));
    final dt = devtools();
    manager.handleConnect(dt);
    await Future<void>.delayed(Duration.zero);
    expect(dt.topics, ['contentScriptConnected']);
    expect((dt.posted.single as Map)['args'], [3, 'page', 'https://app/3']);
  });

  test('enabling one frame disables the others', () {
    final dt = devtools();
    final a = contentScript(0);
    final b = contentScript(1);
    manager.handleConnect(dt);
    manager.handleConnect(a);
    manager.handleConnect(b);
    a.receive(msg('backendReady'));
    b.receive(msg('backendReady'));
    dt.receive(msg('enableFrameConnection', [1, tabId]));
    expect(tabs[tabId]!.contentScripts[0]!.enabled, isFalse);
    expect(tabs[tabId]!.contentScripts[1]!.enabled, isTrue);
    dt.receive(msg('getRoutes'));
    expect(b.topics.last, 'getRoutes');
    expect(a.topics, isNot(contains('getRoutes')));
  });

  test('devtools disconnect shuts down content scripts', () {
    final dt = devtools();
    final cs = contentScript(0);
    manager.handleConnect(dt);
    manager.handleConnect(cs);
    cs.receive(msg('backendReady'));
    dt.receive(msg('enableFrameConnection', [0, tabId]));
    dt.disconnect();
    expect(cs.topics.last, 'devtoolsShutdown');
    expect(tabs[tabId]!.contentScripts[0]!.enabled, isFalse);
    expect(tabs[tabId]!.devtools, isNull);
  });

  test('content script disconnect notifies devtools and cleans up the tab', () {
    final dt = devtools();
    final cs = contentScript(0);
    manager.handleConnect(dt);
    manager.handleConnect(cs);
    cs.receive(msg('backendReady'));
    cs.disconnect();
    expect(dt.topics.last, 'contentScriptDisconnected');
    expect(tabs[tabId]?.contentScripts ?? const {}, isEmpty);
  });
}
