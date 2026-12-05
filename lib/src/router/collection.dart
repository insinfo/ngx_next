part of 'router_library.dart';

// Port of angular/packages/router/src/utils/collection.ts plus the
// `MaybeAsync` plumbing (RxJS `wrapIntoObservable` / `firstValueFrom`).

bool shallowEqualArrays(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; ++i) {
    if (!_shallowEqualValues(a[i], b[i])) return false;
  }
  return true;
}

bool _shallowEqualValues(Object? a, Object? b) {
  if (a is Map && b is Map) return shallowEqual(a, b);
  if (a is UrlSegment && b is UrlSegment) {
    // `shallowEqual` on two UrlSegment objects compares their own keys
    // (`path`, `parameters`) with `===`.
    return a.path == b.path && identical(a.parameters, b.parameters);
  }
  return identical(a, b) || a == b;
}

/// Shallow comparison of two maps (Angular's `shallowEqual`): same keys, and
/// equal values (arrays compared as sorted sets of strings).
bool shallowEqual(Map<Object?, Object?>? a, Map<Object?, Object?>? b) {
  if (a == null || b == null || a.length != b.length) return false;
  for (final entry in a.entries) {
    final key = entry.key;
    if (!equalArraysOrString(entry.value, b[key])) return false;
  }
  return true;
}

/// Compares two values: arrays by their sorted contents, anything else by
/// equality (JavaScript `===` on strings/numbers).
bool equalArraysOrString(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    final aSorted = [for (final v in a) jsString(v)]..sort();
    final bSorted = [for (final v in b) jsString(v)]..sort();
    for (var i = 0; i < aSorted.length; i++) {
      if (aSorted[i] != bSorted[i]) return false;
    }
    return true;
  }
  return identical(a, b) || a == b;
}

T? last<T>(List<T> a) => a.isNotEmpty ? a[a.length - 1] : null;

/// Resolves a `MaybeAsync<T>` value: a plain value, a [Future] or a
/// [Stream] (first emitted value, like `firstValueFrom`; an empty stream
/// fails with [EmptyError]). Synchronous values stay synchronous.
FutureOr<T> wrapIntoFutureOr<T>(Object? value) {
  if (value is Future) return value.then((v) => v as T);
  if (value is Stream) return firstValueFrom<T>(value);
  return value as T;
}

/// Like RxJS `firstValueFrom`: completes with the first value of [stream] and
/// cancels the subscription; fails with [EmptyError] if the stream completes
/// without emitting.
Future<T> firstValueFrom<T>(Stream<Object?> stream) {
  final completer = Completer<T>();
  late StreamSubscription<Object?> sub;
  var done = false;
  sub = stream.listen((v) {
    if (done) return;
    done = true;
    sub.cancel();
    completer.complete(v as T);
  }, onError: (Object e, StackTrace st) {
    if (done) return;
    done = true;
    sub.cancel();
    completer.completeError(e, st);
  }, onDone: () {
    if (done) return;
    done = true;
    completer.completeError(EmptyError());
  }, cancelOnError: true);
  return completer.future;
}

/// Calls [fn] with the value of [value] (sync when it is not a Future).
@pragma('vm:prefer-inline')
FutureOr<R> thenOr<T, R>(FutureOr<T> value, FutureOr<R> Function(T value) fn) {
  if (value is Future<T>) return value.then(fn);
  return fn(value);
}
