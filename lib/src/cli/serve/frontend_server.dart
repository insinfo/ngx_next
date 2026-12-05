// Client for the Dart SDK's resident frontend_server
// (bin/snapshots/frontend_server_aot.dart.snapshot), the incremental
// compiler behind `flutter run`. It is driven over stdin/stdout:
//
//   compile <entry-uri>
//   recompile <entry-uri> <key>\n<invalidated uri>...\n<key>
//   accept | reject | quit
//
// and answers each compile/recompile with
//
//   result <boundary>
//   <diagnostics...>
//   <boundary>
//   [+<added source uri> | -<removed source uri>]...
//   <boundary> <output dill> <error count>
//
// (`reject` answers with `result <boundary>` / `<boundary>`). A bare
// `<boundary>` where the output line is expected means the compiler crashed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class FrontendServerResult {
  FrontendServerResult({required this.outputFile, required this.errorCount, required this.output, this.added = const [], this.removed = const []});

  /// Null if the compiler failed without producing output.
  final String? outputFile;
  final int errorCount;

  /// Compiler messages (CFE format).
  final String output;
  final List<String> added;
  final List<String> removed;

  bool get crashed => outputFile == null;
}

/// Incremental parser of the frontend_server stdout protocol.
class FrontendServerOutputParser {
  String? _boundary;
  bool _expectSources = true;
  bool _inSources = false;
  final StringBuffer _output = StringBuffer();
  final List<String> _added = [];
  final List<String> _removed = [];

  /// Prepares for the answer to a compile/recompile ([expectSources] true)
  /// or a reject (false).
  void reset({required bool expectSources}) {
    _boundary = null;
    _expectSources = expectSources;
    _inSources = false;
    _output.clear();
    _added.clear();
    _removed.clear();
  }

  /// Feeds one stdout line; returns the result when the answer is complete.
  FrontendServerResult? addLine(String line) {
    final boundary = _boundary;
    if (boundary == null) {
      if (line.startsWith('result ')) {
        _boundary = line.substring('result '.length).trim();
      }
      // Anything else before the boundary is stray output: ignore it.
      return null;
    }
    if (line.startsWith(boundary)) {
      final rest = line.substring(boundary.length).trim();
      if (rest.isEmpty) {
        if (_expectSources && !_inSources) {
          _inSources = true;
          return null;
        }
        // A reject is answered with a bare boundary; for a compile, a bare
        // boundary after the sources section means no output (crash).
        return _finish(null, _expectSources ? 1 : 0);
      }
      final space = rest.lastIndexOf(' ');
      final file = space < 0 ? rest : rest.substring(0, space);
      final errors = space < 0 ? 0 : int.tryParse(rest.substring(space + 1)) ?? 0;
      return _finish(file, errors);
    }
    if (_inSources) {
      if (line.startsWith('+')) {
        _added.add(line.substring(1));
      } else if (line.startsWith('-')) {
        _removed.add(line.substring(1));
      }
      return null;
    }
    _output.writeln(line);
    return null;
  }

  FrontendServerResult _finish(String? file, int errors) {
    final r = FrontendServerResult(
      outputFile: file,
      errorCount: errors,
      output: _output.toString(),
      added: List.of(_added),
      removed: List.of(_removed),
    );
    reset(expectSources: true);
    return r;
  }
}

class FrontendServerException implements Exception {
  FrontendServerException(this.message);
  final String message;
  @override
  String toString() => 'FrontendServerException: $message';
}

/// A running frontend_server process. Requests are serialized.
class FrontendServerClient {
  FrontendServerClient._(this._process) {
    _process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(_onLine, onDone: _onDone);
    _process.stderr.transform(utf8.decoder).listen((s) {
      _stderr.write(s);
      // Keep only a bounded tail (crash traces) in memory.
      if (_stderr.length > 64 * 1024) {
        final text = _stderr.toString();
        _stderr
          ..clear()
          ..write(text.substring(text.length - 32 * 1024));
      }
    });
    _process.exitCode.then((code) => _exitCode = code);
  }

  /// Starts the AOT frontend_server from [sdkRoot]. [args] are the
  /// compiler options (target, platform, packages, output, ...).
  static Future<FrontendServerClient> start({
    required String aotRuntime,
    required String snapshot,
    required List<String> args,
    String? workingDirectory,
  }) async {
    final process = await Process.start(aotRuntime, [snapshot, ...args], workingDirectory: workingDirectory);
    return FrontendServerClient._(process);
  }

  final Process _process;
  final FrontendServerOutputParser _parser = FrontendServerOutputParser();
  final StringBuffer _stderr = StringBuffer();
  Completer<FrontendServerResult>? _pending;
  Future<void> _lock = Future<void>.value();
  int? _exitCode;
  int _keys = 0;

  int get pid => _process.pid;
  Future<int> get exitCode => _process.exitCode;

  void _onLine(String line) {
    final r = _parser.addLine(line);
    if (r != null) {
      final p = _pending;
      _pending = null;
      p?.complete(r);
    }
  }

  void _onDone() {
    final p = _pending;
    _pending = null;
    p?.completeError(FrontendServerException('frontend_server exited${_exitCode == null ? '' : ' with code $_exitCode'}.\n$_stderr'));
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _lock.then((_) => action());
    _lock = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<FrontendServerResult> _request(String text, {required bool expectSources}) {
    final c = Completer<FrontendServerResult>();
    _parser.reset(expectSources: expectSources);
    _pending = c;
    _process.stdin.write(text);
    return c.future;
  }

  /// Full compilation of [entryUri].
  Future<FrontendServerResult> compile(String entryUri) =>
      _serialized(() => _request('compile $entryUri\n', expectSources: true));

  /// Incremental compilation after [invalidated] URIs changed.
  Future<FrontendServerResult> recompile(String entryUri, Iterable<String> invalidated) => _serialized(() {
        final key = 'ngx-${_keys++}-${DateTime.now().microsecondsSinceEpoch}';
        final b = StringBuffer('recompile $entryUri $key\n');
        for (final u in invalidated) {
          b.writeln(u);
        }
        b.writeln(key);
        return _request(b.toString(), expectSources: true);
      });

  /// Accepts the last compilation result (no answer).
  Future<void> accept() => _serialized(() async => _process.stdin.write('accept\n'));

  /// Rejects the last compilation result; the next recompile starts from
  /// the last accepted state.
  Future<void> reject() => _serialized(() => _request('reject\n', expectSources: false));

  /// Asks the compiler to exit, killing it if it does not within [timeout].
  Future<void> quit({Duration timeout = const Duration(seconds: 2)}) async {
    if (_exitCode != null) return;
    try {
      _process.stdin.write('quit\n');
      await _process.stdin.flush();
    } on Object {
      // stdin already closed.
    }
    try {
      await _process.exitCode.timeout(timeout);
    } on TimeoutException {
      _process.kill(ProcessSignal.sigkill);
      await _process.exitCode;
    }
  }

  /// Recent stderr output (crash traces).
  String get stderrTail => _stderr.toString();
}
