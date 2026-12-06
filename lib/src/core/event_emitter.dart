// Port of angular/packages/core/src/event_emitter.ts.
//
// Synchronous, re-entrant broadcast stream used for the NgZone events
// (`onUnstable`, `onMicrotaskEmpty`, `onStable`, `onError`), the forms
// observables (`valueChanges`, `statusChanges`, `events`) and for
// decorator-style outputs (`ngModelChange`, `ngSubmit`).
//
// Angular backs these with RxJS `Subject`/`EventEmitter`: emission is
// synchronous and *re-entrant* (a subscriber may cause the same subject to
// emit again while it is delivering; the nested value is delivered
// depth-first). Forms logic depends on this ordering. Dart's
// `StreamController.broadcast(sync: true)` throws a `StateError` on
// re-entrant `add` ("Cannot fire new event. Controller is already firing an
// event"), so it cannot be used here.
//
// Delivery follows RxJS semantics:
// * listeners are snapshotted at emission time (copy-on-write list), so
//   subscribing/unsubscribing during an emission affects the next emission;
// * an exception thrown by a listener does not abort the emission nor reach
//   the emitter: it is reported to the listener's zone as an uncaught error
//   (RxJS `reportUnhandledError`);
// * a paused subscription buffers events and delivers them on resume
//   (the `StreamSubscription` contract);
// * a listener runs in the zone it subscribed in (the Dart `Stream`
//   contract), whereas an RxJS subscriber runs in the zone that emits.
//
// Allocation-free when nobody listens.
import 'dart:async';

/// A synchronous, re-entrant broadcast [Stream] (Angular's `EventEmitter` /
/// RxJS `Subject` counterpart).
class EventEmitter<T> extends Stream<T> {
  /// Creates an emitter. Angular's `isAsync` flag is not supported: the
  /// framework only uses synchronous emitters.
  EventEmitter();

  static const List<Object?> _noSubs = <Object?>[];

  // Copy-on-write: replaced (never mutated) when listeners change, so an
  // in-flight emission keeps iterating its own snapshot.
  List<Object?> _subs = _noSubs;
  bool _closed = false;

  @override
  bool get isBroadcast => true;

  /// Whether any subscription is active.
  bool get hasListeners => _subs.isNotEmpty;

  /// Whether [close] was called.
  bool get isClosed => _closed;

  /// Emits [value] synchronously to every current subscriber
  /// (Angular's `EventEmitter.emit` / `Subject.next`).
  void emit(T value) {
    if (_closed) return;
    final subs = _subs;
    for (var i = 0; i < subs.length; i++) {
      (subs[i]! as _EmitterSubscription<T>)._add(value);
    }
  }

  /// Alias of [emit] (RxJS `Subject.next`).
  @pragma('vm:prefer-inline')
  void add(T value) => emit(value);

  /// Emits an error to every subscriber.
  void addError(Object error, [StackTrace? stackTrace]) {
    if (_closed) return;
    final st = stackTrace ?? StackTrace.current;
    final subs = _subs;
    for (var i = 0; i < subs.length; i++) {
      (subs[i]! as _EmitterSubscription<T>)._addError(error, st);
    }
  }

  /// Completes the stream: subscribers receive `onDone` and are removed.
  void close() {
    if (_closed) return;
    _closed = true;
    final subs = _subs;
    _subs = _noSubs;
    for (var i = 0; i < subs.length; i++) {
      (subs[i]! as _EmitterSubscription<T>)._close();
    }
  }

  @override
  StreamSubscription<T> listen(void Function(T event)? onData,
      {Function? onError, void Function()? onDone, bool? cancelOnError}) {
    final sub = _EmitterSubscription<T>(this, onData, onError, onDone, cancelOnError ?? false);
    if (_closed) {
      // Late listeners of a closed broadcast stream only get `done`.
      scheduleMicrotask(sub._close);
      return sub;
    }
    final current = _subs;
    final next = List<Object?>.filled(current.length + 1, null);
    for (var i = 0; i < current.length; i++) {
      next[i] = current[i];
    }
    next[current.length] = sub;
    _subs = next;
    return sub;
  }

  void _remove(_EmitterSubscription<T> sub) {
    final current = _subs;
    final index = current.indexOf(sub);
    if (index < 0) return;
    if (current.length == 1) {
      _subs = _noSubs;
      return;
    }
    final next = List<Object?>.filled(current.length - 1, null);
    for (var i = 0, j = 0; i < current.length; i++) {
      if (i != index) next[j++] = current[i];
    }
    _subs = next;
  }
}

final class _EmitterSubscription<T> implements StreamSubscription<T> {
  _EmitterSubscription(this._emitter, void Function(T)? onData, Function? onError, void Function()? onDone,
      this._cancelOnError)
      : _zone = Zone.current {
    this.onData(onData);
    this.onError(onError);
    this.onDone(onDone);
  }

  final EventEmitter<T> _emitter;
  final Zone _zone;
  final bool _cancelOnError;
  void Function(T)? _onData;
  void Function(Object, StackTrace)? _onError;
  void Function()? _onDone;
  int _pauseCount = 0;
  bool _cancelled = false;

  /// Events received while paused (value, error record or done marker).
  List<Object?>? _buffer;

  @override
  bool get isPaused => _pauseCount > 0;

  @override
  void onData(void Function(T data)? handleData) {
    _onData = handleData == null ? null : _zone.registerUnaryCallback<void, T>(handleData);
  }

  @override
  void onError(Function? handleError) {
    if (handleError == null) {
      _onError = null;
    } else if (handleError is void Function(Object, StackTrace)) {
      _onError = _zone.registerBinaryCallback<void, Object, StackTrace>(handleError);
    } else if (handleError is void Function(Object)) {
      final f = _zone.registerUnaryCallback<void, Object>(handleError);
      _onError = (Object e, StackTrace _) => f(e);
    } else {
      throw ArgumentError('handleError callback must take either an Object (the error), '
          'or both an Object (the error) and a StackTrace.');
    }
  }

  @override
  void onDone(void Function()? handleDone) {
    _onDone = handleDone == null ? null : _zone.registerCallback<void>(handleDone);
  }

  void _add(T value) {
    if (_cancelled) return;
    if (_pauseCount > 0) {
      (_buffer ??= <Object?>[]).add(_Boxed<T>(value));
      return;
    }
    final f = _onData;
    if (f != null) _zone.runUnaryGuarded<T>(f, value);
  }

  void _addError(Object error, StackTrace st) {
    if (_cancelled) return;
    if (_pauseCount > 0) {
      (_buffer ??= <Object?>[]).add(_ErrorEvent(error, st));
      return;
    }
    final f = _onError;
    if (f != null) {
      _zone.runBinaryGuarded<Object, StackTrace>(f, error, st);
    } else {
      _zone.handleUncaughtError(error, st);
    }
    if (_cancelOnError) cancel();
  }

  void _close() {
    if (_cancelled) return;
    if (_pauseCount > 0) {
      (_buffer ??= <Object?>[]).add(_doneEvent);
      return;
    }
    _cancelled = true;
    final f = _onDone;
    if (f != null) _zone.runGuarded(f);
  }

  @override
  void pause([Future<void>? resumeSignal]) {
    if (_cancelled) return;
    _pauseCount++;
    resumeSignal?.whenComplete(resume);
  }

  @override
  void resume() {
    if (_cancelled || _pauseCount == 0) return;
    _pauseCount--;
    if (_pauseCount > 0) return;
    final buffer = _buffer;
    if (buffer == null) return;
    _buffer = null;
    for (final e in buffer) {
      if (_cancelled || _pauseCount > 0) {
        // Re-paused while draining: keep the rest.
        (_buffer ??= <Object?>[]).add(e);
        continue;
      }
      if (e is _Boxed<T>) {
        _add(e.value);
      } else if (e is _ErrorEvent) {
        _addError(e.error, e.stackTrace);
      } else {
        _close();
      }
    }
  }

  @override
  Future<void> cancel() {
    if (!_cancelled) {
      _cancelled = true;
      _buffer = null;
      _emitter._remove(this);
    }
    return Future<void>.value();
  }

  @override
  Future<E> asFuture<E>([E? futureValue]) {
    final completer = Completer<E>();
    _onDone = () => completer.complete(futureValue as E);
    _onError = (Object e, StackTrace st) {
      cancel();
      completer.completeError(e, st);
    };
    return completer.future;
  }
}

final class _Boxed<T> {
  _Boxed(this.value);
  final T value;
}

final class _ErrorEvent {
  _ErrorEvent(this.error, this.stackTrace);
  final Object error;
  final StackTrace stackTrace;
}

const Object _doneEvent = Object();
