// An LSP client for tests. It talks to a server either in memory (stream
// controllers around NgxLanguageServer) or over a child process's stdio, and
// uses the server's own framing so the byte-level protocol is exercised.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/language_server/json_rpc.dart';
import 'package:ngx_next/src/language_server/options.dart';
import 'package:ngx_next/src/language_server/project_manager.dart';
import 'package:ngx_next/src/language_server/server.dart';
import 'package:ngx_next/src/language_server/uri.dart';

import 'fake_language_service.dart';

/// Client capabilities resembling VS Code's.
const vscodeCapabilities = <String, Object?>{
  'workspace': {
    'workspaceEdit': {'documentChanges': true},
    'didChangeWatchedFiles': {'dynamicRegistration': true},
    'inlayHint': {'refreshSupport': true},
  },
  'textDocument': {
    'completion': {
      'completionItem': {
        'snippetSupport': true,
        'documentationFormat': ['markdown', 'plaintext'],
        'resolveSupport': {
          'properties': ['documentation', 'detail', 'additionalTextEdits'],
        },
      },
    },
    'hover': {
      'contentFormat': ['markdown', 'plaintext'],
    },
    'rename': {'prepareSupport': true},
    'codeAction': {
      'dataSupport': true,
      'resolveSupport': {
        'properties': ['edit'],
      },
    },
    'signatureHelp': {
      'signatureInformation': {
        'parameterInformation': {'labelOffsetSupport': true},
      },
    },
    'documentSymbol': {'hierarchicalDocumentSymbolSupport': true},
    'foldingRange': {'lineFoldingOnly': true},
  },
};

class LspTestClient {
  LspTestClient._(this._send, Stream<List<int>> fromServer, this.exitCode) {
    final framer = MessageFramer(_onMessage, (e) => throw StateError('bad frame from server: $e'));
    _subscription = fromServer.listen(framer.add);
  }

  /// Starts an in-memory server whose language services are fakes.
  factory LspTestClient.inMemory({
    LanguageServerOptions options = const LanguageServerOptions(diagnosticsDelay: Duration(milliseconds: 20)),
    LanguageServiceFactory? factory,
    bool usesDartSdk = false,
  }) {
    final toServer = StreamController<List<int>>();
    final fromServer = StreamController<List<int>>();
    final server = NgxLanguageServer(
      input: toServer.stream,
      output: fromServer.sink,
      options: options,
      serviceFactory: factory ?? FakeNgxLanguageService.new,
      dartDefinitions: usesDartSdk ? null : (_) => null,
    );
    final client = LspTestClient._(toServer.add, fromServer.stream, server.run());
    client._closeInput = toServer.close;
    return client;
  }

  /// Starts a server process (`dart <script> args`) and talks over its stdio.
  static Future<LspTestClient> spawn(List<String> dartArgs, {Map<String, String>? environment}) async {
    final process = await Process.start(Platform.resolvedExecutable, dartArgs, environment: environment);
    final stderrLines = <String>[];
    process.stderr.transform(utf8.decoder).listen(stderrLines.add);
    final client = LspTestClient._(process.stdin.add, process.stdout, process.exitCode)
      ..process = process
      ..stderrOutput = stderrLines;
    client._closeInput = () => process.stdin.close();
    return client;
  }

  final void Function(List<int> bytes) _send;
  final Future<int> exitCode;
  late final StreamSubscription<List<int>> _subscription;
  Future<void> Function()? _closeInput;

  /// Set once [close] shut the server's input: like a disconnected client,
  /// nothing more is written (server requests still in flight go unanswered).
  bool _inputClosed = false;
  Process? process;
  List<String> stderrOutput = const [];

  int _nextId = 1;
  final _pending = <Object, Completer<Map<String, Object?>>>{};
  final _notifications = <Map<String, Object?>>[];
  final _unconsumed = <Map<String, Object?>>[];
  final _waiters = <({String method, bool Function(Map<String, Object?>) test, Completer<Map<String, Object?>> c})>[];

  /// Requests the server sent to the client (answered with `null`).
  final serverRequests = <Map<String, Object?>>[];

  List<Map<String, Object?>> notifications(String method) => [
        for (final n in _notifications)
          if (n['method'] == method) n,
      ];

  void _onMessage(String body) {
    final json = jsonDecode(body) as Map<String, Object?>;
    final method = json['method'];
    if (method is String) {
      if (json.containsKey('id')) {
        serverRequests.add(json);
        _write({'jsonrpc': '2.0', 'id': json['id'], 'result': null});
        return;
      }
      _notifications.add(json);
      for (final w in _waiters) {
        if (w.method == method && w.test(json)) {
          _waiters.remove(w);
          w.c.complete(json);
          return;
        }
      }
      _unconsumed.add(json);
      return;
    }
    _pending.remove(json['id'])?.complete(json);
  }

  void _write(Map<String, Object?> message) {
    if (!_inputClosed) _send(encodeMessage(message));
  }

  /// Sends raw bytes (for framing tests).
  void sendBytes(List<int> bytes) => _send(bytes);

  /// Sends a request and returns the raw response message.
  Future<Map<String, Object?>> requestRaw(String method,
      [Object? params, Object? id, Duration timeout = const Duration(seconds: 10)]) {
    final requestId = id ?? _nextId++;
    final c = _pending[requestId] = Completer<Map<String, Object?>>();
    _write({'jsonrpc': '2.0', 'id': requestId, 'method': method, if (params != null) 'params': params});
    return c.future.timeout(timeout);
  }

  /// Sends a request and returns its result, or throws the [ResponseError].
  Future<Object?> request(String method, [Object? params, Duration timeout = const Duration(seconds: 10)]) async {
    final response = await requestRaw(method, params, null, timeout);
    final error = response['error'];
    if (error is Map<String, Object?>) {
      throw ResponseError(error['code']! as int, error['message']! as String, error['data']);
    }
    return response['result'];
  }

  /// Allocates an id for [requestRaw] (cancellation tests).
  int nextId() => _nextId++;

  void notify(String method, [Object? params]) =>
      _write({'jsonrpc': '2.0', 'method': method, if (params != null) 'params': params});

  /// The next notification [method] (optionally matching [where]), including
  /// one that already arrived and was not consumed yet.
  Future<Map<String, Object?>> nextNotification(String method, {bool Function(Map<String, Object?> params)? where}) {
    bool test(Map<String, Object?> n) => where == null || where(n['params']! as Map<String, Object?>);
    final c = Completer<Map<String, Object?>>();
    final queued = _unconsumed.where((n) => n['method'] == method && test(n)).firstOrNull;
    if (queued != null) {
      _unconsumed.remove(queued);
      c.complete(queued);
    } else {
      _waiters.add((method: method, test: test, c: c));
    }
    return c.future.timeout(const Duration(seconds: 10)).then((n) => n['params']! as Map<String, Object?>);
  }

  /// Forgets notifications that nobody waited for.
  void clearNotifications() => _unconsumed.clear();

  /// Waits for the publishDiagnostics of [uri].
  Future<Map<String, Object?>> diagnosticsFor(String uri) =>
      nextNotification('textDocument/publishDiagnostics', where: (p) => p['uri'] == uri);

  Future<Map<String, Object?>> initialize({
    Map<String, Object?> capabilities = vscodeCapabilities,
    List<String> workspaceFolders = const [],
    Object? initializationOptions,
  }) async {
    final result = await request('initialize', {
      'processId': pid,
      'rootUri': workspaceFolders.isEmpty ? null : pathToUri(workspaceFolders.first),
      'capabilities': capabilities,
      if (workspaceFolders.isNotEmpty)
        'workspaceFolders': [
          for (final f in workspaceFolders) {'uri': pathToUri(f), 'name': basename(f)},
        ],
      if (initializationOptions != null) 'initializationOptions': initializationOptions,
    },
        // The first request also waits for a spawned server process to start.
        const Duration(seconds: 60));
    notify('initialized', <String, Object?>{});
    return result! as Map<String, Object?>;
  }

  void didOpen(String path, String text, {String? languageId, int version = 1}) {
    notify('textDocument/didOpen', {
      'textDocument': {
        'uri': pathToUri(path),
        'languageId': languageId ?? (path.endsWith('.html') ? 'html' : 'dart'),
        'version': version,
        'text': text,
      },
    });
  }

  Future<void> shutdownAndExit() async {
    await request('shutdown');
    notify('exit');
  }

  /// Closes the server's input; a server process gets a few seconds to exit
  /// on its own before it is killed.
  Future<void> close() async {
    _inputClosed = true;
    await _closeInput?.call();
    final p = process;
    if (p != null) {
      await exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
        p.kill();
        return -1;
      });
    }
    await _subscription.cancel();
  }
}

Map<String, Object?> pos(int line, int character) => {'line': line, 'character': character};

Map<String, Object?> range(int l1, int c1, int l2, int c2) => {'start': pos(l1, c1), 'end': pos(l2, c2)};

Map<String, Object?> textDocument(String path) => {'uri': pathToUri(path)};

/// The path of the file [rel] (`/` separators) of [dir], spelled with the
/// platform separator as the server spells the path of its URI.
String pathIn(Directory dir, String rel) => [dir.path, ...rel.split('/')].join(Platform.pathSeparator);

/// Creates a Dart package directory with [files] (relative paths).
Directory createPackage(Directory parent, String name, Map<String, String> files, {bool usesNgx = true}) {
  final dir = Directory(pathIn(parent, name))..createSync(recursive: true);
  File('${dir.path}/pubspec.yaml').writeAsStringSync(
    'name: $name\nenvironment:\n  sdk: ^3.6.0\n'
    '${usesNgx ? 'dependencies:\n  ngx_next:\n    path: ../ngx_next\n' : ''}',
  );
  for (final entry in files.entries) {
    File('${dir.path}/${entry.key}')
      ..createSync(recursive: true)
      ..writeAsStringSync(entry.value);
  }
  return dir;
}
