// Port of angular/packages/zone.js/lib/zone-spec/long-stack-trace.ts: the
// stack trace of an error in a timer, microtask, future callback or event
// listener, followed by those of the tasks that led to it.
//
// Zone.js records a task's creation in `onScheduleTask`. Every callback the
// SDK or the renderer stores to run later in a zone is registered with it
// (`Zone.registerCallback` and its variants), so it is recorded there, which
// also covers what is no task in Dart (the listeners of a future or stream).
// `Error.stack` is writable in JavaScript; a Dart error has no trace of its
// own: [LongStackTraces.longStackTrace] gives the one to report.
import 'dart:async';

/// Where and when a callback was registered.
class _Creation {
  final StackTrace stackTrace = StackTrace.current;
  final DateTime timestamp = DateTime.now();
}

/// The creation traces of the callbacks of a zone.
class LongStackTraces {
  /// The most tasks whose stack traces are kept (`longStackTraceLimit`):
  /// a timer that schedules itself again does not keep them all.
  static const int limit = 10;

  /// Of the callback that is running, the last one first.
  List<_Creation> _current = const [];

  /// By the stack trace of an error: the traces of the callback that threw
  /// it. The error is reported after that callback has returned.
  final Expando<List<_Creation>> _byError = Expando('longStackTrace');

  /// Forks [zone] to record the creation of the callbacks registered in the
  /// new zone and its descendants.
  Zone fork(Zone zone) => zone.fork(
        specification: ZoneSpecification(
          registerCallback: <R>(Zone self, ZoneDelegate parent, Zone zone, R Function() f) {
            final creation = _create();
            return parent.registerCallback(zone, () => _run(creation, f));
          },
          registerUnaryCallback: <R, T>(Zone self, ZoneDelegate parent, Zone zone, R Function(T) f) {
            final creation = _create();
            return parent.registerUnaryCallback(zone, (T a) => _run(creation, () => f(a)));
          },
          registerBinaryCallback: <R, T1, T2>(Zone self, ZoneDelegate parent, Zone zone, R Function(T1, T2) f) {
            final creation = _create();
            return parent.registerBinaryCallback(zone, (T1 a, T2 b) => _run(creation, () => f(a, b)));
          },
          errorCallback: (self, parent, zone, error, stackTrace) {
            if (stackTrace != null) _associate(stackTrace, _current);
            return parent.errorCallback(zone, error, stackTrace);
          },
        ),
      );

  List<_Creation> _create() => [_Creation(), ..._current.take(limit - 1)];

  R _run<R>(List<_Creation> creation, R Function() f) {
    final previous = _current;
    _current = creation;
    try {
      return f();
    } catch (_, stackTrace) {
      _associate(stackTrace, creation);
      rethrow;
    } finally {
      _current = previous;
    }
  }

  void _associate(StackTrace stackTrace, List<_Creation> creation) {
    // `StackTrace.empty` is shared by unrelated errors.
    if (creation.isEmpty || identical(stackTrace, StackTrace.empty)) return;
    // The first one: the callback that threw it, not one it went through.
    _byError[stackTrace] ??= creation;
  }

  /// [stackTrace], of an error caught in the zone, followed by the traces of
  /// the tasks that led to it (`getLongStackTrace`).
  StackTrace longStackTrace(StackTrace stackTrace) {
    final creations = _byError[stackTrace] ?? _current;
    if (creations.isEmpty) return stackTrace;
    final lines = _frames(stackTrace);
    var time = DateTime.now();
    for (final creation in creations) {
      final elapsed = time.difference(creation.timestamp).inMilliseconds;
      lines.add('____________________Elapsed $elapsed ms; At: ${creation.timestamp}'.replaceAll(_notWord, '_'));
      lines.addAll(_frames(creation.stackTrace));
      time = creation.timestamp;
    }
    return StackTrace.fromString('${lines.join('\n')}\n');
  }

  /// The lines of [stackTrace], without the frames of this library.
  static List<String> _frames(StackTrace stackTrace) => [
        for (final line in stackTrace.toString().trimRight().split('\n'))
          if (!line.contains('zone/long_stack_trace.dart')) line,
      ];

  static final RegExp _notWord = RegExp(r'\W');
}
