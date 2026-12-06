// Diagnostics collected while parsing CSS (a minimal stand-in for esbuild's
// `logger.Log`). Copyright (c) 2020 Evan Wallace. MIT license, see LICENSE.

/// A parser or lexer message. [offset] and [length] are UTF-16 offsets into
/// the stylesheet source.
final class LogMessage {
  const LogMessage(this.isError, this.offset, this.length, this.text);

  final bool isError;
  final int offset;
  final int length;
  final String text;

  @override
  String toString() => '${isError ? 'error' : 'warning'} at $offset: $text';
}

final class Log {
  final List<LogMessage> messages = [];

  void warning(int offset, int length, String text) =>
      messages.add(LogMessage(false, offset, length, text));

  void error(int offset, int length, String text) =>
      messages.add(LogMessage(true, offset, length, text));

  bool get hasErrors => messages.any((m) => m.isError);
}
