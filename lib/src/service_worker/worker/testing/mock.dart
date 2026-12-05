// Port of angular/packages/service-worker/worker/testing/mock.ts.
import 'dart:async';

import '../../js_json.dart';
import '../../sha1.dart';
import '../manifest.dart';
import '../scope.dart';
import 'fetch.dart';

typedef HeaderMap = Map<String, String>;

class MockFile {
  MockFile(this.path, this.contents, {this.headers = const {}, required this.hashThisFile});

  final String path;
  final String contents;
  final HeaderMap headers;
  final bool hashThisFile;

  String get hash => sha1(contents);
}

class MockFileSystemBuilder {
  final Map<String, MockFile> _resources = {};

  MockFileSystemBuilder addFile(String path, String contents, [HeaderMap headers = const {}]) {
    _resources[path] = MockFile(path, contents, headers: headers, hashThisFile: true);
    return this;
  }

  MockFileSystemBuilder addUnhashedFile(String path, String contents, [HeaderMap headers = const {}]) {
    _resources[path] = MockFile(path, contents, headers: headers, hashThisFile: false);
    return this;
  }

  MockFileSystem build() => MockFileSystem(Map.of(_resources));
}

class MockFileSystem {
  MockFileSystem(this._resources);

  final Map<String, MockFile> _resources;

  MockFile? lookup(String path) => _resources[path];

  MockFileSystemBuilder extend() {
    final builder = MockFileSystemBuilder();
    for (final res in _resources.values) {
      if (res.hashThisFile) {
        builder.addFile(res.path, res.contents, res.headers);
      } else {
        builder.addUnhashedFile(res.path, res.contents, res.headers);
      }
    }
    return builder;
  }

  List<String> list() => _resources.keys.toList();
}

class MockServerStateBuilder {
  String _rootDir = '/';
  Map<String, MockResponse> _resources = {};
  Set<String> _errors = {};

  MockServerStateBuilder withRootDirectory(String newRootDir) {
    // Update existing resources/errors.
    final oldRootDir = _rootDir;
    String updateRootDir(String path) =>
        path.startsWith(oldRootDir) ? _joinPaths(newRootDir, path.substring(oldRootDir.length)) : path;

    _resources = {for (final e in _resources.entries) updateRootDir(e.key): e.value.clone()};
    _errors = {for (final url in _errors) updateRootDir(url)};

    // Set `rootDir` for future resource/error additions.
    _rootDir = newRootDir;
    return this;
  }

  MockServerStateBuilder withStaticFiles(MockFileSystem dir) {
    for (final path in dir.list()) {
      final file = dir.lookup(path)!;
      _resources[_joinPaths(_rootDir, path)] = MockResponse(file.contents, headers: file.headers);
    }
    return this;
  }

  MockServerStateBuilder withManifest(Manifest manifest) {
    _resources[_joinPaths(_rootDir, 'ngsw.json')] = MockResponse(jsJsonStringify(manifest.json));
    return this;
  }

  MockServerStateBuilder withRedirect(String from, String to) {
    _resources[from] = MockResponse('', redirected: true, url: to);
    return this;
  }

  MockServerStateBuilder withError(String url) {
    _errors.add(url);
    return this;
  }

  /// A snapshot of the current resources and errors.
  MockServerState build() => MockServerState(Map.of(_resources), Set.of(_errors));
}

/// A mock server: answers requests from its resources, records them, and
/// can be paused or taken offline.
class MockServerState {
  MockServerState(this._resources, this._errors) {
    _resetNextRequest();
  }

  final Map<String, SwResponse> _resources;
  final Set<String> _errors;
  List<SwRequest> _requests = [];
  Future<void> _gate = Future<void>.value();
  Completer<void>? _resolve;
  late Completer<SwRequest> _nextRequest;
  bool online = true;

  /// When set, [fetch] delegates to it (like
  /// `spyOn(server, 'fetch').and.callFake(...)`).
  Future<SwResponse> Function(SwRequest req)? fetchOverride;

  /// Completes with the next request made to this server.
  Future<SwRequest> get nextRequest => _nextRequest.future;

  void _resetNextRequest() => _nextRequest = Completer<SwRequest>();

  Future<SwResponse> fetch(SwRequest req) async {
    final override = fetchOverride;
    if (override != null) return override(req);

    final nextRequest = _nextRequest;
    _resetNextRequest();
    nextRequest.complete(req);

    await _gate;

    if (!online) throw StateError('Offline.');

    _requests.add(req);

    if (req.credentials == 'include' || req.mode == 'no-cors') {
      return MockResponse(null, status: 0, statusText: '', type: 'opaque');
    }
    final url = req.url.split('?')[0];
    final resource = _resources[url];
    if (resource != null) {
      final response = resource.clone();
      if (response.redirected && req.redirect == 'error') {
        throw StateError('Redirect disallowed by request policy.');
      }
      return response;
    }
    if (_errors.contains(url)) throw StateError('Intentional failure!');
    return MockResponse(null, status: 404, statusText: 'Not Found');
  }

  void pause() {
    final completer = _resolve = Completer<void>();
    _gate = completer.future;
  }

  void unpause() {
    final resolve = _resolve;
    if (resolve == null) return;
    _resolve = null;
    resolve.complete();
  }

  List<SwRequest> getRequestsFor(String url) => [
        for (final req in _requests)
          if (req.url.split('?')[0] == url) req,
      ];

  void assertSawRequestFor(String url) {
    if (!sawRequestFor(url)) throw StateError('Expected request for $url, got none.');
  }

  void assertNoRequestFor(String url) {
    if (sawRequestFor(url)) throw StateError('Expected no request for $url but saw one.');
  }

  bool sawRequestFor(String url) {
    final matching = getRequestsFor(url);
    if (matching.isNotEmpty) {
      _requests = [
        for (final req in _requests)
          if (!identical(req, matching.first)) req,
      ];
      return true;
    }
    return false;
  }

  void assertNoOtherRequests() {
    if (!noOtherRequests()) {
      throw StateError('Expected no other requests, got requests for '
          '${_requests.map((req) => req.url.split('?')[0]).join(', ')}');
    }
  }

  bool noOtherRequests() => _requests.isEmpty;

  void clearRequests() => _requests = [];

  void reset() {
    clearRequests();
    _resetNextRequest();
    _gate = Future<void>.value();
    _resolve = null;
    online = true;
    fetchOverride = null;
  }
}

Manifest tmpManifestSingleAssetGroup(MockFileSystem fs) {
  final files = fs.list();
  final hashTable = {for (final path in files) path: fs.lookup(path)!.hash};
  return Manifest({
    'configVersion': 1,
    'timestamp': 1234567890123,
    'index': '/index.html',
    'assetGroups': [
      {
        'name': 'group',
        'installMode': 'prefetch',
        'updateMode': 'prefetch',
        'urls': files,
        'patterns': <String>[],
        'cacheQueryOptions': {'ignoreVary': true},
      },
    ],
    'navigationUrls': <Object?>[],
    'navigationRequestStrategy': 'performance',
    'hashTable': hashTable,
  });
}

/// The `hashTable` of a manifest for [fs]: hashed files only, under
/// [baseHref]; hashes of [breakHashes] files are reversed.
Map<String, String> tmpHashTableForFs(MockFileSystem fs,
    {Map<String, bool> breakHashes = const {}, String baseHref = '/'}) {
  final table = <String, String>{};
  for (final filePath in fs.list()) {
    final urlPath = _joinPaths(baseHref, filePath);
    final file = fs.lookup(filePath)!;
    if (file.hashThisFile) {
      table[urlPath] = file.hash;
      if (breakHashes[filePath] ?? false) {
        table[urlPath] = String.fromCharCodes(table[urlPath]!.codeUnits.reversed);
      }
    }
  }
  return table;
}

Map<String, String> tmpHashTable(Manifest manifest) => Map.of(manifest.hashTable);

/// Joins two path segments, ensuring that there is exactly one slash (`/`)
/// between them.
String _joinPaths(String path1, String path2) =>
    '${path1.replaceFirst(RegExp(r'/$'), '')}/${path2.replaceFirst(RegExp(r'^/'), '')}';
