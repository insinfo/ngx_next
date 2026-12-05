// Platform-neutral equivalent of the DOM `AbortController`/`AbortSignal`
// pair, used by debouncers and resource loaders of signal forms.
//
// Named `FormAbort*` to avoid clashing with `package:web`'s DOM types.

/// Signals that an operation should be aborted (DOM `AbortSignal`).
class FormAbortSignal {
  FormAbortSignal._();

  bool _aborted = false;
  Object? _reason;
  List<void Function()>? _listeners;

  /// Whether [FormAbortController.abort] was called.
  bool get aborted => _aborted;

  /// The reason passed to [FormAbortController.abort].
  Object? get reason => _reason;

  /// Registers [listener] to run once when aborted (immediately is never: if
  /// already aborted the listener is not called, as in the DOM).
  void addListener(void Function() listener) {
    if (_aborted) return;
    (_listeners ??= []).add(listener);
  }

  void removeListener(void Function() listener) => _listeners?.remove(listener);

  /// Throws [reason] if aborted (DOM `throwIfAborted`).
  void throwIfAborted() {
    if (_aborted) throw _reason ?? const FormAbortError();
  }

  void _abort(Object? reason) {
    if (_aborted) return;
    _aborted = true;
    _reason = reason ?? const FormAbortError();
    final listeners = _listeners;
    _listeners = null;
    if (listeners != null) {
      for (final l in listeners) {
        l();
      }
    }
  }
}

/// Creates a [FormAbortSignal] that can be aborted (DOM `AbortController`).
class FormAbortController {
  final FormAbortSignal signal = FormAbortSignal._();

  void abort([Object? reason]) => signal._abort(reason);
}

/// Default abort reason (DOM `AbortError` DOMException).
class FormAbortError implements Exception {
  const FormAbortError();
  @override
  String toString() => 'AbortError: The operation was aborted.';
}
