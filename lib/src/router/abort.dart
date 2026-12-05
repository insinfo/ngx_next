part of 'router_library.dart';

// Minimal port of the DOM `AbortController`/`AbortSignal` used by the
// navigation pipeline (utils/abort_signal_to_observable.ts).

/// The default abort reason (`DOMException` named `AbortError`).
class AbortError implements Exception {
  const AbortError([this.message = 'signal is aborted without reason']);
  final String message;
  @override
  String toString() => 'AbortError: $message';
}

/// Signal side of [AbortController].
class AbortSignal {
  bool _aborted = false;
  Object? _reason;
  List<void Function()>? _listeners;

  bool get aborted => _aborted;
  Object? get reason => _reason;

  /// Registers [listener] for the abort; returns a function removing it.
  void Function() onAbort(void Function() listener) {
    if (_aborted) {
      listener();
      return () {};
    }
    (_listeners ??= []).add(listener);
    return () => _listeners?.remove(listener);
  }

  void _abort(Object reason) {
    if (_aborted) return;
    _aborted = true;
    _reason = reason;
    final listeners = _listeners;
    _listeners = null;
    if (listeners == null) return;
    for (final l in listeners) {
      l();
    }
  }

  /// Throws `Error(reason)` when aborted (as the recognizer does).
  void throwIfAborted() {
    if (_aborted) throw StateError('$_reason');
  }
}

/// Port of the DOM `AbortController`.
class AbortController {
  final AbortSignal signal = AbortSignal();

  void abort([Object? reason]) => signal._abort(reason ?? const AbortError());
}

/// Completes with [_emptyResult] when [signal] aborts before [future]
/// (RxJS `takeUntil(abortSignalToObservable(signal))`).
FutureOr<Object?> _takeUntilAbort(FutureOr<Object?> value, AbortSignal? signal) {
  if (signal == null || value is! Future<Object?>) return value;
  if (signal.aborted) return _emptyResult;
  final completer = Completer<Object?>();
  late void Function() remove;
  remove = signal.onAbort(() {
    if (!completer.isCompleted) completer.complete(_emptyResult);
  });
  value.then((v) {
    remove();
    if (!completer.isCompleted) completer.complete(v);
  }, onError: (Object e, StackTrace st) {
    remove();
    if (!completer.isCompleted) completer.completeError(e, st);
  });
  return completer.future;
}
