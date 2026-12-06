// `console.warn` / `console.error` counterparts used by dev-mode diagnostics.
// Tests can redirect output through [consoleSink].
import 'console_default.dart' if (dart.library.js_interop) 'console_default_web.dart';

/// Receives console messages: the browser's `console.error` /
/// `console.warn`; elsewhere stderr for errors and `print` for warnings.
/// Level is `'warn'` or `'error'`.
void Function(String level, String message) consoleSink = defaultConsoleSink;

/// `console.warn(message)`.
void consoleWarn(String message) => consoleSink('warn', message);

/// `console.error(message)`.
void consoleError(String message) => consoleSink('error', message);
