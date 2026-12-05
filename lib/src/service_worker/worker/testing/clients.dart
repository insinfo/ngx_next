// Port of angular/packages/service-worker/worker/testing/clients.ts.
import 'dart:async';

import '../scope.dart';

/// In-memory `Client`: records the messages posted to it.
class MockClient implements SwClient {
  MockClient(this.id, this.url, [this.type = 'all', this.frameType = 'top-level']);

  @override
  final String id;
  @override
  String url;
  @override
  final String type;
  @override
  final String frameType;

  /// Messages posted to this client.
  final List<Object?> messages = [];
  final StreamController<Object?> _queue = StreamController<Object?>.broadcast(sync: true);

  /// The messages posted to this client, as they are posted (Angular's
  /// `queue` subject).
  Stream<Object?> get queue => _queue.stream;
  int lastFocusedAt = 0;

  @override
  void postMessage(Object? message) {
    messages.add(message);
    _queue.add(message);
  }
}

/// In-memory `WindowClient`.
class MockWindowClient extends MockClient implements SwWindowClient {
  MockWindowClient(String id, String url, [String frameType = 'top-level']) : super(id, url, 'window', frameType);

  @override
  bool focused = false;
  @override
  final String visibilityState = 'visible';

  /// Number of [focus] calls.
  int focusCount = 0;

  /// URLs passed to [navigate].
  final List<String> navigations = [];

  @override
  Future<SwWindowClient> focus() async {
    // This is only used for relatively ordering clients based on focus order,
    // so we don't need to use `Adapter.time`.
    lastFocusedAt = DateTime.now().microsecondsSinceEpoch;
    focused = true;
    focusCount++;
    return this;
  }

  @override
  Future<SwWindowClient?> navigate(String url) async {
    navigations.add(url);
    this.url = url;
    return this;
  }
}

/// In-memory `Clients`.
class MockClients implements SwClients {
  final Map<String, MockClient> _clients = {};

  /// URLs passed to [openWindow].
  final List<String> openedWindows = [];

  /// Number of [claim] calls.
  int claimCount = 0;

  /// When set, [matchAll] returns its result instead (like
  /// `spyOn(scope.clients, 'matchAll').and.returnValue(...)`).
  Future<List<SwClient>> Function({String? type})? matchAllOverride;

  void add(String clientId, String url, [String type = 'window']) {
    final existingClient = _clients[clientId];
    if (existingClient != null) {
      if (existingClient.url == url) return;
      throw StateError('Trying to add mock client with same ID (${existingClient.id}) and different URL '
          '(${existingClient.url} --> $url)');
    }
    _clients[clientId] = type == 'window' ? MockWindowClient(clientId, url) : MockClient(clientId, url, type);
  }

  void remove(String clientId) => _clients.remove(clientId);

  @override
  Future<SwClient?> get(String id) async => _clients[id];

  MockClient? getMock(String id) => _clients[id];

  @override
  Future<List<SwClient>> matchAll({String? type, bool includeUncontrolled = false}) async {
    final override = matchAllOverride;
    if (override != null) return override(type: type);
    final t = type ?? 'window';
    final allClients = _clients.values.toList();
    final matchedClients = t == 'all' ? allClients : allClients.where((client) => client.type == t).toList();

    // Order clients according to the spec
    // (https://w3c.github.io/ServiceWorker/#clients-matchall): in most
    // recently focused then most recently created order, with window clients
    // before other clients. (Stable sorts, like JavaScript's.)
    final ordered = matchedClients.reversed.toList();
    _stableSort(ordered, (a, b) => b.lastFocusedAt - a.lastFocusedAt);
    _stableSort(ordered, (a, b) => (b.type == 'window' ? 1 : 0) - (a.type == 'window' ? 1 : 0));
    return ordered;
  }

  @override
  Future<SwWindowClient?> openWindow(String url) async {
    openedWindows.add(url);
    return null;
  }

  @override
  Future<void> claim() async {
    claimCount++;
  }
}

void _stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((x, y) {
    final c = compare(x.$2, y.$2);
    return c != 0 ? c : x.$1 - y.$1;
  });
  for (var i = 0; i < list.length; i++) {
    list[i] = indexed[i].$2;
  }
}
