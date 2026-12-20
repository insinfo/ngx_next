// The Dart code of a project as the Dart analysis server of the SDK
// (`dart language-server`) understands it: what Angular's language service
// asks TypeScript's.
//
// Templates and the classes they use are understood without it. It tells what
// `x.member` names in arbitrary Dart code, for references and renames. The
// server is started when it is first needed, and stopped when it has not been
// used for a while: it takes as much memory as the one of the editor.
import 'dart:async';
import 'dart:io';

import '../language_service/api.dart';
import '../language_service/types.dart' show SdkLibraries;
import 'json_rpc.dart';
import 'logger.dart';
import 'protocol.dart';
import 'text_document.dart';
import 'uri.dart';

/// Finds the declarations of the names of the Dart code of a project.
abstract interface class DartDefinitions {
  /// The declarations of the names at [places], in their order; null for
  /// those unknown after [timeout].
  Future<List<List<LsLocation>?>> definitionsOf(List<LsLocation> places, Duration timeout);

  Future<void> dispose();
}

/// The path of [path] without symbolic links, which tells files apart.
String realPath(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return path;
  }
}

class DartAnalysisServer implements DartDefinitions {
  DartAnalysisServer({
    required String root,
    required this.sdk,
    required this.documents,
    required this.logger,
    this.idleTime = const Duration(minutes: 2),
  }) : root = realPath(root);

  /// The server for the package at [root], with the Dart SDK at [sdk] or the
  /// one found ([SdkLibraries.locate]); null without any.
  static DartAnalysisServer? forProject(String root,
      {String? sdk, DocumentStore? documents, ServerLogger? logger, Duration? idleTime}) {
    final found = SdkLibraries.locate(explicit: sdk);
    if (found == null) return null;
    return DartAnalysisServer(
        root: root,
        sdk: found,
        documents: documents ?? DocumentStore(),
        logger: logger ?? ServerLogger(),
        idleTime: idleTime ?? const Duration(minutes: 2));
  }

  /// The package to analyze, and the Dart SDK to use.
  final String root;
  final String sdk;

  /// The documents open in the editor, whose text may not be saved.
  final DocumentStore documents;
  final ServerLogger logger;
  final Duration idleTime;

  Future<JsonRpcConnection?>? _starting;
  Process? _process;
  Timer? _idle;
  int _pending = 0;
  bool _disposed = false;

  /// The text of the documents open in the server, by path.
  final _opened = <String, ({int version, String text})>{};

  /// The process of the server while it runs (exposed for tests).
  Process? get process => _process;

  @override
  Future<List<List<LsLocation>?>> definitionsOf(List<LsLocation> places, Duration timeout) async {
    final out = List<List<LsLocation>?>.filled(places.length, null);
    if (_disposed || places.isEmpty) return out;
    _idle?.cancel();
    _pending++;
    try {
      await () async {
        final connection = await (_starting ??= _start());
        if (connection == null) return;
        _syncDocuments(connection);
        final paths = <String, String>{};
        await Future.wait([
          for (final (i, place) in places.indexed)
            _definition(connection, paths[place.path] ??= realPath(place.path), place.range.start)
                .then((found) => out[i] = found),
        ]);
      }()
          .timeout(timeout);
    } on TimeoutException {
      logger.warn('The Dart analysis server did not answer in ${timeout.inSeconds}s');
    } finally {
      _pending--;
      _scheduleStop();
    }
    // A late answer must not change what is returned.
    return [...out];
  }

  Future<List<LsLocation>?> _definition(JsonRpcConnection connection, String path, LsPosition at) async {
    try {
      final result = await connection.sendRequest('textDocument/definition', {
        'textDocument': {'uri': pathToUri(path)},
        'position': {'line': at.line, 'character': at.character},
      });
      final found = <LsLocation>[];
      for (final location in result is List<Object?> ? result : [result]) {
        if (location is! Map<String, Object?>) continue;
        final target = uriToPath(asString(location['uri'], 'uri'));
        final start = positionFromJson(asMap(location['range'], 'range')['start']);
        if (target != null) found.add(LsLocation(realPath(target), LsRange(start, start)));
      }
      return found.isEmpty ? null : found;
    } on ResponseError catch (e) {
      logger.verbose('[dart] definition in $path: $e');
      return null;
    }
  }

  Future<JsonRpcConnection?> _start() async {
    final executable = joinPath(joinPath(sdk, 'bin'), Platform.isWindows ? 'dart.exe' : 'dart');
    logger.info('Starting the Dart analysis server of $sdk for $root');
    final Process process;
    try {
      process = await Process.start(
          executable, ['language-server', '--client-id=ngx-language-server', '--suppress-analytics'],
          workingDirectory: root);
    } on ProcessException catch (e) {
      logger.warn('Cannot start the Dart analysis server: ${e.message}');
      return null;
    }
    if (_disposed) {
      process.kill();
      return null;
    }
    _process = process;
    // Writing to a server that exited is not an error of this one.
    process.stdin.done.ignore();
    process.stderr.transform(systemEncoding.decoder).listen((text) => logger.verbose('[dart] ${text.trimRight()}'));
    final connection = JsonRpcConnection(process.stdout, process.stdin, log: logger.verbose)
      // What it asks for and tells an editor is of no use here.
      ..fallbackRequestHandler = ((_, __) => null)
      ..fallbackNotificationHandler = (_) {};
    connection.listen();
    unawaited(process.exitCode.then((code) {
      logger.info('The Dart analysis server exited with code $code');
      if (identical(_process, process)) _forget();
      return connection.close();
    }));
    try {
      final uri = pathToUri(root);
      await connection.sendRequest('initialize', {
        'processId': pid,
        'rootUri': uri,
        'workspaceFolders': [
          {'uri': uri, 'name': basename(root)},
        ],
        'capabilities': <String, Object?>{},
        'initializationOptions': {'suggestFromUnimportedLibraries': false},
      });
      connection.sendNotification('initialized', <String, Object?>{});
      return connection;
    } on ResponseError catch (e) {
      logger.warn('The Dart analysis server did not start: ${e.message}');
      return null;
    }
  }

  /// Gives the server the text of the open documents.
  void _syncDocuments(JsonRpcConnection connection) {
    final open = <String, String>{
      for (final document in documents.all)
        if (document.path case final path? when path.endsWith('.dart')) realPath(path): document.text,
    };
    for (final path in _opened.keys.toList()) {
      if (open.containsKey(path)) continue;
      _opened.remove(path);
      connection.sendNotification('textDocument/didClose', {
        'textDocument': {'uri': pathToUri(path)},
      });
    }
    open.forEach((path, text) {
      final opened = _opened[path];
      if (opened?.text == text || !isWithin(root, path)) return;
      final version = (opened?.version ?? 0) + 1;
      _opened[path] = (version: version, text: text);
      final uri = pathToUri(path);
      if (opened == null) {
        connection.sendNotification('textDocument/didOpen', {
          'textDocument': {'uri': uri, 'languageId': 'dart', 'version': version, 'text': text},
        });
      } else {
        connection.sendNotification('textDocument/didChange', {
          'textDocument': {'uri': uri, 'version': version},
          'contentChanges': [
            {'text': text},
          ],
        });
      }
    });
  }

  void _scheduleStop() {
    _idle?.cancel();
    if (_pending > 0 || _disposed) return;
    _idle = Timer(idleTime, () => unawaited(_stop()));
  }

  void _forget() {
    _process = null;
    _starting = null;
    _opened.clear();
  }

  Future<void> _stop() async {
    _idle?.cancel();
    final process = _process;
    final starting = _starting;
    _forget();
    if (process == null) return;
    final connection = await starting;
    if (connection != null) {
      unawaited(connection.sendRequest('shutdown').then((_) => connection.sendNotification('exit')).catchError((_) {}));
    }
    // On Windows, killing `dart` leaves the process it runs the server in: the
    // server gets the time to stop by itself.
    await process.exitCode.timeout(const Duration(seconds: 5), onTimeout: () {
      process.stdin.close().ignore();
      process.kill(ProcessSignal.sigkill);
      return process.exitCode;
    });
  }

  @override
  Future<void> dispose() {
    _disposed = true;
    return _stop();
  }
}
