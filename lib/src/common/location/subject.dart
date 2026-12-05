// Synchronous multicast streams with RxJS `Subject` / `BehaviorSubject`
// semantics, used where Angular's router and `Location` use RxJS subjects.
//
// Why not `StreamController.broadcast(sync: true)`: a sync broadcast
// controller throws when a listener adds an event while another event is
// being delivered to several listeners ("Cannot fire new event. Controller is
// already firing an event"). Angular code relies on re-entrant emission (for
// example a `NavigationStart` listener that starts a new navigation, which
// synchronously emits `NavigationCancel`). These subjects deliver events
// synchronously and depth-first, like RxJS, and support re-entrancy.
import 'dart:async';

/// A synchronous, re-entrant, multicast [Stream] (RxJS `Subject`).
///
/// * Events are delivered synchronously to every current listener, in
///   subscription order, in the zone where each listener subscribed.
/// * Emitting from inside a listener is allowed and is delivered depth-first
///   (as RxJS does).
/// * Errors thrown by listeners are reported to their zone and do not stop
///   delivery to the other listeners.
/// * Paused subscriptions buffer events and receive them on resume.
class Subject<T> extends Stream<T> implements StreamSink<T> {
  Subject();

  // Copy-on-write: delivery iterates over a snapshot, so listeners can
  // subscribe/unsubscribe while an event is delivered.
  List<_SubjectSubscription<T>> _subscriptions = const [];
  bool _closed = false;
  final Completer<void> _done = Completer<void>();

  /// Whether [close] was called.
  bool get isClosed => _closed;

  /// Whether at least one listener is subscribed.
  bool get hasListener => _subscriptions.isNotEmpty;

  @override
  bool get isBroadcast => true;

  @override
  StreamSubscription<T> listen(void Function(T event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _listen(onData, onError, onDone, cancelOnError ?? false, replay: true);

  _SubjectSubscription<T> _listen(
      void Function(T event)? onData, Function? onError, void Function()? onDone, bool cancelOnError,
      {required bool replay}) {
    final sub = _SubjectSubscription<T>(this, onData, onError, onDone, cancelOnError);
    if (_closed) {
      // Like RxJS: subscribing to a completed subject only completes.
      sub._scheduleDone();
      return sub;
    }
    _subscriptions = [..._subscriptions, sub];
    if (replay) onSubscribe(sub);
    return sub;
  }

  /// Hook for subclasses, called right after a listener subscribed.
  void onSubscribe(StreamSubscription<T> subscription) {}

  /// Emits [value] to all listeners (RxJS `next`).
  @override
  void add(T value) {
    if (_closed) return;
    final subs = _subscriptions;
    for (var i = 0; i < subs.length; i++) {
      subs[i]._sendData(value);
    }
  }

  /// RxJS-style alias of [add].
  void next(T value) => add(value);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (_closed) return;
    final st = stackTrace ?? StackTrace.current;
    final subs = _subscriptions;
    for (var i = 0; i < subs.length; i++) {
      subs[i]._sendError(error, st);
    }
  }

  @override
  Future<void> addStream(Stream<T> stream) {
    final c = Completer<void>();
    stream.listen(add, onError: addError, onDone: c.complete);
    return c.future;
  }

  /// Completes the subject: listeners receive `onDone` and are removed.
  @override
  Future<void> close() {
    if (_closed) return done;
    _closed = true;
    final subs = _subscriptions;
    _subscriptions = const [];
    for (var i = 0; i < subs.length; i++) {
      subs[i]._sendDone();
    }
    if (!_done.isCompleted) _done.complete();
    return done;
  }

  /// Removes all listeners without completing them (RxJS `unsubscribe` on a
  /// subject): further events are dropped.
  void unsubscribeAll() {
    for (final s in _subscriptions) {
      s._cancelled = true;
    }
    _subscriptions = const [];
  }

  @override
  Future<void> get done => _done.future;

  void _remove(_SubjectSubscription<T> sub) {
    final subs = _subscriptions;
    final i = subs.indexOf(sub);
    if (i < 0) return;
    _subscriptions = [...subs.sublist(0, i), ...subs.sublist(i + 1)];
  }
}

/// A [Subject] holding a current value, replayed to new listeners (RxJS
/// `BehaviorSubject`).
///
/// The current value is replayed in a microtask after `listen` (Dart
/// streams never deliver events from inside `listen`: combinators such as
/// `map` or `first` install their handlers after `listen` returned), followed
/// in order by any value emitted in the meantime. Read [value] for the
/// current value synchronously, and listen to [changes] for the later
/// values only.
class BehaviorSubject<T> extends Subject<T> {
  BehaviorSubject(this._value);

  T _value;

  /// The current value (RxJS `getValue()`).
  T get value => _value;

  /// The values emitted after `listen`, without the replay of the current
  /// value (RxJS `subject.pipe(skip(1))`).
  Stream<T> get changes => _BehaviorSubjectChanges<T>(this);

  @override
  void add(T value) {
    if (_closed) return;
    _value = value;
    super.add(value);
  }

  @override
  void onSubscribe(StreamSubscription<T> subscription) {
    (subscription as _SubjectSubscription<T>)._deferInitial(_value);
  }
}

class _BehaviorSubjectChanges<T> extends Stream<T> {
  _BehaviorSubjectChanges(this._subject);

  final BehaviorSubject<T> _subject;

  @override
  bool get isBroadcast => true;

  @override
  StreamSubscription<T> listen(void Function(T event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _subject._listen(onData, onError, onDone, cancelOnError ?? false, replay: false);
}

class _SubjectSubscription<T> implements StreamSubscription<T> {
  _SubjectSubscription(this._subject, void Function(T)? onData, Function? onError, void Function()? onDone,
      this._cancelOnError)
      : _zone = Zone.current {
    this.onData(onData);
    this.onError(onError);
    this.onDone(onDone);
  }

  final Subject<T> _subject;
  final Zone _zone;
  final bool _cancelOnError;
  void Function(T)? _onData;
  Function? _onError;
  void Function()? _onDone;
  bool _cancelled = false;
  int _pauseCount = 0;

  /// Events received while paused (or before a deferred initial replay).
  List<_Event<T>>? _buffer;
  bool _flushScheduled = false;

  @override
  void onData(void Function(T data)? handleData) {
    _onData = handleData == null ? null : _zone.registerUnaryCallback<void, T>(handleData);
  }

  @override
  void onError(Function? handleError) {
    _onError = handleError;
  }

  @override
  void onDone(void Function()? handleDone) {
    _onDone = handleDone == null ? null : _zone.registerCallback(handleDone);
  }

  @override
  bool get isPaused => _pauseCount > 0;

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
    if (_pauseCount == 0 && _buffer != null) _scheduleFlush();
  }

  @override
  Future<void> cancel() {
    if (!_cancelled) {
      _cancelled = true;
      _buffer = null;
      _subject._remove(this);
    }
    return Future<void>.value();
  }

  @override
  Future<E> asFuture<E>([E? futureValue]) {
    final c = Completer<E>();
    onDone(() => c.complete(futureValue as E));
    onError((Object e, StackTrace st) {
      cancel();
      c.completeError(e, st);
    });
    return c.future;
  }

  void _deferInitial(T value) {
    (_buffer ??= []).add(_Event<T>.data(value));
    _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    _zone.scheduleMicrotask(_flush);
  }

  void _flush() {
    _flushScheduled = false;
    while (!_cancelled && _pauseCount == 0) {
      final buffer = _buffer;
      if (buffer == null || buffer.isEmpty) {
        _buffer = null;
        return;
      }
      final e = buffer.removeAt(0);
      if (buffer.isEmpty) _buffer = null;
      _dispatch(e);
    }
  }

  void _sendData(T value) {
    if (_cancelled) return;
    if (_pauseCount > 0 || _buffer != null) {
      (_buffer ??= []).add(_Event<T>.data(value));
      if (_pauseCount == 0) _scheduleFlush();
      return;
    }
    _deliverData(value);
  }

  void _sendError(Object error, StackTrace st) {
    if (_cancelled) return;
    if (_pauseCount > 0 || _buffer != null) {
      (_buffer ??= []).add(_Event<T>.error(error, st));
      if (_pauseCount == 0) _scheduleFlush();
      return;
    }
    _deliverError(error, st);
  }

  void _sendDone() {
    if (_cancelled) return;
    if (_pauseCount > 0 || _buffer != null) {
      (_buffer ??= []).add(_Event<T>.done());
      if (_pauseCount == 0) _scheduleFlush();
      return;
    }
    _deliverDone();
  }

  void _scheduleDone() {
    (_buffer ??= []).add(_Event<T>.done());
    _scheduleFlush();
  }

  void _dispatch(_Event<T> e) {
    switch (e.kind) {
      case _EventKind.data:
        _deliverData(e.value as T);
      case _EventKind.error:
        _deliverError(e.error!, e.stackTrace!);
      case _EventKind.done:
        _deliverDone();
    }
  }

  void _deliverData(T value) {
    final handler = _onData;
    if (handler == null) return;
    _zone.runUnaryGuarded(handler, value);
  }

  void _deliverError(Object error, StackTrace st) {
    final handler = _onError;
    if (_cancelOnError) cancel();
    if (handler == null) {
      _zone.handleUncaughtError(error, st);
      return;
    }
    if (handler is void Function(Object, StackTrace)) {
      _zone.runBinaryGuarded(handler, error, st);
    } else if (handler is void Function(Object)) {
      _zone.runUnaryGuarded(handler, error);
    } else {
      throw ArgumentError('onError callback must take either an Object (the error), '
          'or both an Object (the error) and a StackTrace.');
    }
  }

  void _deliverDone() {
    final wasCancelled = _cancelled;
    _cancelled = true;
    _subject._remove(this);
    if (wasCancelled) return;
    final handler = _onDone;
    if (handler != null) _zone.runGuarded(handler);
  }
}

enum _EventKind { data, error, done }

class _Event<T> {
  _Event.data(this.value)
      : kind = _EventKind.data,
        error = null,
        stackTrace = null;
  _Event.error(Object this.error, StackTrace this.stackTrace)
      : kind = _EventKind.error,
        value = null;
  _Event.done()
      : kind = _EventKind.done,
        value = null,
        error = null,
        stackTrace = null;

  final _EventKind kind;
  final T? value;
  final Object? error;
  final StackTrace? stackTrace;
}
