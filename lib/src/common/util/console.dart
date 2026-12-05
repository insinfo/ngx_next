// `console.warn` / `console.error` counterparts used by dev-mode diagnostics.
// Tests can redirect output through [consoleSink].

/// Receives console messages; defaults to `print`. Level is `'warn'` or
/// `'error'`.
void Function(String level, String message) consoleSink = _print;

// ignore: avoid_print
void _print(String level, String message) => print(message);

/// `console.warn(message)`.
void consoleWarn(String message) => consoleSink('warn', message);

/// `console.error(message)`.
void consoleError(String message) => consoleSink('error', message);
