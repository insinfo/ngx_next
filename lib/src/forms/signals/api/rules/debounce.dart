// Port of angular/packages/forms/signals/src/api/rules/debounce.ts.
import 'dart:async';

import '../../field/debounce.dart';
import '../../schema/path_node.dart';
import '../../schema/schema.dart';
import '../../util/abort.dart';
import '../types.dart';

/// Debounces the synchronization of control values into the model at
/// [path]. [config] is a `Duration`, a number of milliseconds (`int`), the
/// string `'blur'` (sync when the control is touched) or a [Debouncer].
void debounce<TValue>(SchemaPath<TValue> path, Object config) {
  assertPathIsCurrent(path);
  final pathNode = FieldPathNode.unwrapFieldPath(path);
  final debouncer = _normalizeDebouncer(config);
  pathNode.builder.addMetadataRule(DEBOUNCER, (_) => debouncer);
}

Debouncer<Object?> _normalizeDebouncer(Object debouncer) {
  if (debouncer is Function) return debouncer as Debouncer<Object?>;
  if (debouncer == 'blur') return _debounceUntilBlur;
  final Duration duration;
  if (debouncer is Duration) {
    duration = debouncer;
  } else if (debouncer is num) {
    duration = Duration(microseconds: (debouncer * 1000).round());
  } else {
    throw ArgumentError.value(
        debouncer, 'config', "must be a Duration, a number of milliseconds, 'blur' or a Debouncer");
  }
  if (duration > Duration.zero) return _debounceForDuration(duration);
  return _immediate;
}

Debouncer<Object?> _debounceForDuration(Duration duration) {
  return (_, FormAbortSignal abortSignal) {
    final completer = Completer<void>();
    late final Timer timer;
    void onAbort() {
      timer.cancel();
      if (!completer.isCompleted) completer.complete();
    }

    timer = Timer(duration, () {
      abortSignal.removeListener(onAbort);
      if (!completer.isCompleted) completer.complete();
    });
    abortSignal.addListener(onAbort);
    return completer.future;
  };
}

FutureOr<void> _debounceUntilBlur(FieldContext<Object?> _, FormAbortSignal abortSignal) {
  final completer = Completer<void>();
  abortSignal.addListener(completer.complete);
  return completer.future;
}

FutureOr<void> _immediate(FieldContext<Object?> _, FormAbortSignal __) {}
