// The `dfdev/1` protocol of DartForge's resident processes, one JSON object
// per line on stdin and stdout (docs/DEV-PROTOCOLO.md of DartForge): the
// JavaScript compiler (`dartforge dev --protocol`, dartforge_compiler.dart)
// and the template generator (`dartforge ngx --protocol`,
// dartforge_ngx_build_step.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'diagnostics.dart';

/// The protocol both processes speak.
const String dfdevProtocol = 'dfdev/1';

/// A diagnostic of a `compiled` answer (`diagnostics` or `warnings`), reported
/// as [source]: the message, and the source line and caret of `rendered`.
Diagnostic dfdevDiagnostic(Map<String, Object?> json, {required String source, required String root}) {
  final file = json['file'] as String?;
  final rendered = (json['rendered'] as String? ?? '').split('\n');
  return Diagnostic(
    source: source,
    severity: json['severity'] == 'error' ? Severity.error : Severity.warning,
    message: json['message'] as String? ?? '',
    file: file == null ? null : relativizePath(file, root),
    line: json['line'] as int?,
    column: json['column'] as int?,
    code: json['code'] as String?,
    context: rendered.skip(1).join('\n'),
  );
}

/// A running DartForge process that speaks `dfdev/1` (`dartforge dev
/// --protocol`, `dartforge ngx --protocol`). Its requests are serialized.
class DfdevSession {
  DfdevSession._(this._process) {
    final stdoutDone = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine, onError: (Object _) {})
        .asFuture<void>();
    final stderrDone = _process.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((s) {
      _stderr.write(s);
      if (_stderr.length > 64 * 1024) {
        final text = _stderr.toString();
        _stderr
          ..clear()
          ..write(text.substring(text.length - 32 * 1024));
      }
    }, onError: (Object _) {}).asFuture<void>();
    // The exit is reported through the pending request.
    _process.stdin.done.then((_) {}, onError: (Object _) {});
    _process.exitCode.then((code) async {
      await Future.wait([stdoutDone, stderrDone]).timeout(const Duration(seconds: 5), onTimeout: () => []);
      exitCode = code;
      if (!_hello.isCompleted) _hello.complete(null);
      _pending?.complete(null);
      _pending = null;
    });
  }

  static Future<DfdevSession> start(String executable, List<String> arguments, {required String workingDirectory}) async =>
      DfdevSession._(await Process.start(executable, arguments, workingDirectory: workingDirectory));

  final Process _process;
  final StringBuffer _stderr = StringBuffer();
  final Completer<Map<String, Object?>?> _hello = Completer();
  Completer<Map<String, Object?>?>? _pending;
  Future<void> _lock = Future<void>.value();
  int _id = 0;
  int? exitCode;

  String get stderrTail => _stderr.toString();

  /// The first message, or null when the process exited before it.
  Future<Map<String, Object?>?> get hello => _hello.future;

  void _onLine(String line) {
    final Object? message;
    try {
      message = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (message is! Map<String, Object?>) return;
    if (message['t'] == 'hello') {
      if (!_hello.isCompleted) _hello.complete(message);
    } else if (message['id'] == _id) {
      final pending = _pending;
      _pending = null;
      pending?.complete(message);
    }
  }

  /// The answer to a `compile` with [fields], or null when the process
  /// exited.
  Future<Map<String, Object?>?> compile(Map<String, Object?> fields) {
    final answer = _lock.then((_) {
      if (exitCode != null) return null;
      final pending = _pending = Completer<Map<String, Object?>?>();
      _send({'t': 'compile', 'id': ++_id, ...fields});
      return pending.future;
    });
    _lock = answer.then((_) {});
    return answer;
  }

  void _send(Map<String, Object?> message) {
    try {
      _process.stdin.writeln(jsonEncode(message));
    } on Object {
      // The process exited: answered by its exit.
    }
  }

  /// Asks the compiler to stop, and kills it when it does not.
  Future<void> end({Duration timeout = const Duration(seconds: 2)}) async {
    if (exitCode != null) return;
    _send({'t': 'end'});
    try {
      await _process.exitCode.timeout(timeout);
    } on TimeoutException {
      _process.kill(ProcessSignal.sigkill);
      await _process.exitCode;
    }
  }
}
