// Client for the Dart SDK's resident frontend_server
// (bin/snapshots/frontend_server_aot.dart.snapshot), the incremental
// compiler behind `flutter run`. It is driven over stdin/stdout:
//
//   compile <entry-uri>
//   recompile <entry-uri> <key>\n<invalidated uri>...\n<key>
//   accept | reject | reset | quit
//
// and answers each compile/recompile with
//
//   result <boundary>
//   <diagnostics...>
//   <boundary>
//   [+<added source uri> | -<removed source uri>]...
//   <boundary> <output dill> <error count>
//
// (`reject` answers with `result <boundary>` / `<boundary>`). After `reset`,
// which has no answer, the output of a recompile is the whole program instead
// of the libraries that were compiled again. A bare
// `<boundary>` where the output line is expected means the compiler failed;
// the process exiting before it answers (e.g. DDC throwing on code it cannot
// compile) is a crash: the pending request is answered with a crash result
// carrying the diagnostics printed so far and the process's stderr, and later
// requests are answered the same way at once.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

class FrontendServerResult {
  FrontendServerResult(
      {required this.outputFile,
      required this.errorCount,
      required this.output,
      this.added = const [],
      this.removed = const [],
      this.exitCode,
      this.stderr = ''});

  /// Null if the compiler failed without producing output.
  final String? outputFile;
  final int errorCount;

  /// Compiler messages (CFE format).
  final String output;
  final List<String> added;
  final List<String> removed;

  /// The exit code when the process exited before answering (see
  /// [exited]).
  final int? exitCode;

  /// The process's recent stderr output when it exited (crash trace).
  final String stderr;

  bool get crashed => outputFile == null;

  /// Whether the process exited instead of answering: it cannot be used
  /// any more.
  bool get exited => exitCode != null;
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

  /// The answer of a compiler that exited with [exitCode] before
  /// completing it: what it printed so far, and [stderr].
  FrontendServerResult exited(int exitCode, String stderr) {
    final r = FrontendServerResult(
        outputFile: null, errorCount: 1, output: _output.toString(), exitCode: exitCode, stderr: stderr);
    reset(expectSources: true);
    return r;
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

/// A running frontend_server process. Requests are serialized.
class FrontendServerClient {
  FrontendServerClient._(this._process) {
    final stdoutDone = Completer<void>();
    final stderrDone = Completer<void>();
    _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine, onDone: stdoutDone.complete, onError: (Object _) {});
    _process.stderr.transform(utf8.decoder).listen((s) {
      _stderr.write(s);
      // Keep only a bounded tail (crash traces) in memory.
      if (_stderr.length > 64 * 1024) {
        final text = _stderr.toString();
        _stderr
          ..clear()
          ..write(text.substring(text.length - 32 * 1024));
      }
    }, onDone: stderrDone.complete, onError: (Object _) {});
    // Writing to the stdin of a process that exited fails asynchronously;
    // the exit is reported through the pending request instead.
    _process.stdin.done.then((_) {}, onError: (Object _) {});
    _process.exitCode.then((code) async {
      // Every line it printed, its whole stderr, then the answer.
      await Future.wait([stdoutDone.future, stderrDone.future]).timeout(const Duration(seconds: 5), onTimeout: () => []);
      _exitCode = code;
      _onExit(code);
    });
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

  /// Whether the process has exited (every request then answers a crash).
  bool get hasExited => _exitCode != null;

  void _onLine(String line) {
    final r = _parser.addLine(line);
    if (r != null) {
      final p = _pending;
      _pending = null;
      p?.complete(r);
    }
  }

  void _onExit(int code) {
    final p = _pending;
    _pending = null;
    p?.complete(_parser.exited(code, _stderr.toString()));
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _lock.then((_) => action());
    _lock = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  Future<FrontendServerResult> _request(String text, {required bool expectSources}) {
    final c = Completer<FrontendServerResult>();
    _parser.reset(expectSources: expectSources);
    final code = _exitCode;
    if (code != null) return Future.value(_parser.exited(code, _stderr.toString()));
    _pending = c;
    try {
      _process.stdin.write(text);
    } on Object {
      // The process exited: answered by its exit.
    }
    return c.future;
  }

  /// Full compilation of [entryUri].
  Future<FrontendServerResult> compile(String entryUri) =>
      _serialized(() => _request('compile $entryUri\n', expectSources: true));

  /// Incremental compilation after [invalidated] URIs changed. The output has
  /// the libraries that were compiled again.
  Future<FrontendServerResult> recompile(String entryUri, Iterable<String> invalidated) =>
      _recompile(entryUri, invalidated);

  /// As [recompile], but the output is the whole program.
  Future<FrontendServerResult> recompileFull(String entryUri, Iterable<String> invalidated) =>
      _recompile(entryUri, invalidated, before: 'reset\n');

  Future<FrontendServerResult> _recompile(String entryUri, Iterable<String> invalidated, {String before = ''}) =>
      _serialized(() {
        final key = 'ngx-${_keys++}-${DateTime.now().microsecondsSinceEpoch}';
        final b = StringBuffer('${before}recompile $entryUri $key\n');
        for (final u in invalidated) {
          b.writeln(u);
        }
        b.writeln(key);
        return _request(b.toString(), expectSources: true);
      });

  /// Accepts the last compilation result (no answer).
  Future<void> accept() => _serialized(() async {
        if (_exitCode != null) return;
        try {
          _process.stdin.write('accept\n');
        } on Object {
          // Exited.
        }
      });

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
