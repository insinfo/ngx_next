// Server logging: an optional log file (`--logFile`, opened by the client's
// "Open log" command) and optional forwarding to the client console
// (`--logToConsole` -> `window/logMessage`).
import 'dart:io';

import 'options.dart';

/// LSP `MessageType`.
abstract final class MessageType {
  static const error = 1;
  static const warning = 2;
  static const info = 3;
  static const log = 4;
}

class ServerLogger {
  ServerLogger({this.logFile, this.verbosity = LogVerbosity.off, this.toConsole = false}) {
    final path = logFile;
    if (path != null && verbosity != LogVerbosity.off) {
      try {
        final file = File(path);
        file.parent.createSync(recursive: true);
        _file = file.openSync(mode: FileMode.write);
      } on FileSystemException catch (e) {
        stderr.writeln('ngx language-server: cannot open log file $path: ${e.message}');
      }
    }
  }

  final String? logFile;
  final LogVerbosity verbosity;
  final bool toConsole;
  RandomAccessFile? _file;

  /// Sends a `window/logMessage`; installed once the connection exists.
  void Function(int type, String message)? sendToClient;

  /// The log file actually in use, if any.
  String? get activeLogFile => _file == null ? null : logFile;

  void error(String message) => _log(MessageType.error, 'Err', message, LogVerbosity.terse);

  void warn(String message) => _log(MessageType.warning, 'Warn', message, LogVerbosity.terse);

  void info(String message) => _log(MessageType.info, 'Info', message, LogVerbosity.normal);

  void verbose(String message) => _log(MessageType.log, 'Verbose', message, LogVerbosity.verbose);

  void _log(int type, String label, String message, LogVerbosity minimum) {
    final file = _file;
    if (file != null && verbosity.index >= minimum.index) {
      try {
        file.writeStringSync('[$label ${DateTime.now().toIso8601String()}] $message\n');
      } on FileSystemException {
        _file = null;
      }
    }
    final send = sendToClient;
    if (toConsole && send != null && type != MessageType.log) send(type, message);
    if (type == MessageType.error && file == null && !toConsole) stderr.writeln('ngx language-server: $message');
  }

  void close() {
    try {
      _file?.closeSync();
    } on FileSystemException {
      // Already gone.
    }
    _file = null;
  }
}
