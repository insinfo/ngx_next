// Port of angular/packages/service-worker/worker/src/debug.ts: the
// `/ngsw/state` debug page and the debug log.
import 'adapter.dart';
import 'api.dart';
import 'error.dart';
import 'scope.dart';

/// The version reported on the debug page (Angular replaces its placeholder
/// with the package version at build time).
const String swVersion = 'ngx_next-0.1.0-dev.1';
const int _debugLogBufferSize = 100;

/// A logged message.
class DebugMessage {
  DebugMessage(this.time, this.value, this.context, [this.error]);
  final int time;

  /// The message, or the logged error converted to a string.
  final String value;
  final String context;

  /// The logged error, when an error (rather than a message) was logged.
  final Object? error;
}

class DebugHandler implements DebugLogger {
  DebugHandler(this.driver, this.adapter);

  final Debuggable driver;
  final Adapter adapter;

  // There are two debug log message arrays. _debugLogA records new debugging
  // messages. Once it reaches the buffer size, the array is moved to
  // _debugLogB and a new array is assigned to _debugLogA. This ensures that
  // insertion to the debug log is always O(1) no matter the number of logged
  // messages, and that the total number of messages in the log never exceeds
  // 2 * buffer size.
  List<DebugMessage> _debugLogA = [];
  List<DebugMessage> _debugLogB = [];

  /// The logged messages, oldest first (at most 200).
  List<DebugMessage> get messages => [..._debugLogB, ..._debugLogA];

  Future<SwResponse> handleFetch(SwRequest req) async {
    final (state, versions, idle) =
        await (driver.debugState(), driver.debugVersions(), driver.debugIdleState()).wait;

    final msgState = 'NGSW Debug Info:\n'
        '\n'
        'Driver version: $swVersion\n'
        'Driver state: ${state.state} (${state.why})\n'
        'Latest manifest hash: ${state.latestHash ?? 'none'}\n'
        'Last update check: ${since(state.lastUpdateCheck)}';

    final msgVersions = versions
        .map((version) => '=== Version ${version.hash} ===\n\nClients: ${version.clients.join(', ')}')
        .join('\n\n');

    final msgIdle = '=== Idle Task Queue ===\n'
        'Last update tick: ${since(idle.lastTrigger)}\n'
        'Last update run: ${since(idle.lastRun)}\n'
        'Task queue:\n'
        '${idle.queue.map((v) => ' * $v').join('\n')}\n'
        '\n'
        'Debug log:\n'
        '${_formatDebugLog(_debugLogB)}\n'
        '${_formatDebugLog(_debugLogA)}\n';

    return adapter.newResponse(
      '$msgState\n\n$msgVersions\n\n$msgIdle',
      SwResponseInit(headers: adapter.newHeaders(const {'Content-Type': 'text/plain'})),
    );
  }

  /// The time elapsed since [time] (e.g. `1d2h3m4s5u`), or `never`.
  String since(num? time) {
    if (time == null) return 'never';
    var age = adapter.time - time;
    final days = (age / 86400000).floor();
    age = age % 86400000;
    final hours = (age / 3600000).floor();
    age = age % 3600000;
    final minutes = (age / 60000).floor();
    age = age % 60000;
    final seconds = (age / 1000).floor();
    final millis = age % 1000;

    return '${days > 0 ? '${days}d' : ''}'
        '${hours > 0 ? '${hours}h' : ''}'
        '${minutes > 0 ? '${minutes}m' : ''}'
        '${seconds > 0 ? '${seconds}s' : ''}'
        '${millis > 0 ? '${millis}u' : ''}';
  }

  @override
  void log(Object value, [String context = '']) {
    // Rotate the buffers if _debugLogA has grown too large.
    if (_debugLogA.length == _debugLogBufferSize) {
      _debugLogB = _debugLogA;
      _debugLogA = [];
    }
    // Convert errors to string for logging.
    if (value is String) {
      _debugLogA.add(DebugMessage(adapter.time, value, context));
    } else {
      _debugLogA.add(DebugMessage(adapter.time, _errorToString(value), context, value));
    }
  }

  String _errorToString(Object err) =>
      '${errorName(err)}(${errorMessage(err)}, ${err is Error ? err.stackTrace ?? '' : ''})';

  String _formatDebugLog(List<DebugMessage> log) =>
      log.map((entry) => '[${since(entry.time)}] ${entry.value} ${entry.context}').join('\n');
}
