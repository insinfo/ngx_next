/// Public signal API, mirroring `@angular/core` (`render3/reactivity/api.ts`,
/// `signal.ts`, `computed.ts`, `linked_signal.ts`, `untracked.ts`,
/// `asserts.ts`).
///
/// Angular signals are getter functions branded with a `[SIGNAL]` symbol. In
/// Dart a [Signal] is a callable object (`count()` works exactly like in
/// Angular). The implementation classes extend the primitive reactive nodes
/// directly, so a signal *is* its node: reading a signal is one virtual call
/// plus `producerAccessed`, with no closure and no indirection.
library;

import 'primitives/computed.dart';
import 'primitives/equality.dart';
import 'primitives/graph.dart';
import 'primitives/linked_signal.dart';
import 'primitives/signal.dart';
import 'primitives/untracked.dart';

/// A reactive value which notifies consumers of any changes.
///
/// Signals are functions which return their current value. To access the
/// current value of a signal, call it: `count()`.
///
/// Reading a signal inside a reactive context (a [computed], an `effect`, a
/// template) records it as a dependency of that context.
abstract class Signal<T> {
  /// Returns the current value, tracking it as a dependency of the active
  /// reactive context (if any).
  T call();
}

/// A [Signal] with a value that can be mutated via a setter interface.
abstract class WritableSignal<T> extends Signal<T> {
  /// Directly set the signal to a new value, and notify any dependents.
  void set(T value);

  /// Update the value of the signal based on its current value, and notify
  /// any dependents.
  void update(T Function(T value) updateFn);

  /// Returns a readonly version of this signal. Readonly signals can be read
  /// but not changed with `set`/`update`. There is no built-in mechanism that
  /// would prevent deep mutation of the value.
  Signal<T> asReadonly();
}

/// Custom setter for [linkedSignal]/[linkedSignalFrom]: receives the value
/// being set and the raw setter which writes the linked state.
typedef LinkedSignalSetter<D> = void Function(
  D value,
  void Function(D value) rawSet,
);

/// Checks if the given [value] is a reactive signal.
bool isSignal(Object? value) => value is Signal<Object?>;

/// Checks if the given [value] is a writable signal.
bool isWritableSignal(Object? value) => value is WritableSignal<Object?>;

/// Returns the [ReactiveNode] backing [signal] (Angular's `signal[SIGNAL]`).
///
/// Intended for framework/devtools code.
ReactiveNode reactiveNodeOf(Signal<Object?> signal) {
  if (signal is ReactiveNode) return signal as ReactiveNode;
  if (signal is _ReadonlySignal<Object?>) return reactiveNodeOf(signal._source);
  throw ArgumentError.value(
    signal,
    'signal',
    'is not backed by a ReactiveNode',
  );
}

/// Asserts that the current stack frame is not within a reactive context.
/// [debugName] is the name of the API that cannot be used reactively.
void assertNotInReactiveContext(String debugName, [String? extraContext]) {
  if (getActiveConsumer() != null) {
    throw StateError(
      '$debugName() cannot be called from within a reactive context.'
      '${extraContext != null ? ' $extraContext' : ''}',
    );
  }
}

String _describe(String kind, String? debugName, Object? value) =>
    '[$kind${debugName != null && debugName.isNotEmpty ? ' ($debugName)' : ''}: '
    '$value]';

// ---------------------------------------------------------------------------
// signal()
// ---------------------------------------------------------------------------

/// Create a [WritableSignal] that can be set or updated directly.
///
/// [equal] defines equality for values (default: [defaultEquals]); when a new
/// value is equal to the current one, no change is propagated.
WritableSignal<T> signal<T>(
  T initialValue, {
  ValueEqualityFn<T>? equal,
  String? debugName,
}) {
  final node = _WritableSignalImpl<T>(initialValue, equal);
  node.debugName = debugName;
  runPostProducerCreatedFn(node);
  return node;
}

final class _WritableSignalImpl<T> extends SignalNode<T>
    implements WritableSignal<T> {
  _WritableSignalImpl(super.value, super.equal);

  Signal<T>? _readonly;

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  T call() {
    producerAccessed(this);
    return value;
  }

  @override
  void set(T value) => signalSetFn(this, value);

  @override
  void update(T Function(T value) updateFn) => signalUpdateFn(this, updateFn);

  @override
  Signal<T> asReadonly() => _readonly ??= _ReadonlySignal<T>(this);

  @override
  String toString() => _describe('Signal', debugName, value);
}

final class _ReadonlySignal<T> implements Signal<T> {
  _ReadonlySignal(this._source);

  final Signal<T> _source;

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  T call() => _source();

  @override
  String toString() => _source.toString();
}

// ---------------------------------------------------------------------------
// computed()
// ---------------------------------------------------------------------------

/// Create a computed [Signal] which derives a reactive value from an
/// expression.
///
/// The computation is lazy (runs on first read) and memoized (re-runs only
/// when a dependency changed). Errors thrown by [computation] (or by [equal])
/// are cached and re-thrown on every read until a dependency changes.
Signal<T> computed<T>(
  T Function() computation, {
  ValueEqualityFn<T>? equal,
  String? debugName,
}) {
  final node = _ComputedImpl<T>(computation, equal);
  node.debugName = debugName;
  runPostProducerCreatedFn(node);
  return node;
}

final class _ComputedImpl<T> extends ComputedNode<T> implements Signal<T> {
  _ComputedImpl(super.computation, super.equal);

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  T call() => computedGet(this);

  @override
  String toString() {
    Object? v;
    try {
      v = untracked(call);
    } catch (e) {
      v = e;
    }
    return _describe('Computed', debugName, v);
  }
}

// ---------------------------------------------------------------------------
// linkedSignal()
// ---------------------------------------------------------------------------

D _identity<D>(D source, PreviousValue<D, D>? previous) => source;

/// Creates a writable signal whose value is derived from [computation] and is
/// reset to the computed value whenever one of its dependencies changes. It
/// can also be set/updated explicitly in between.
///
/// This is Angular's shorthand form `linkedSignal(() => ...)`. For the
/// `{source, computation(source, previous)}` form use [linkedSignalFrom].
///
/// If [set] is provided, `set()`/`update()` call it with the new value and a
/// `rawSet` function that writes the linked state (Angular's custom setter).
WritableSignal<D> linkedSignal<D>(
  D Function() computation, {
  ValueEqualityFn<D>? equal,
  String? debugName,
  LinkedSignalSetter<D>? set,
}) {
  final node = _LinkedSignalImpl<D, D>(computation, _identity<D>, equal, set);
  node.debugName = debugName;
  runPostProducerCreatedFn(node);
  return node;
}

/// Creates a writable signal whose value is reset to
/// `computation(source(), previous)` whenever [source] changes, where
/// `previous` holds the previous source value and linked value (`null` on the
/// first computation or after an error).
///
/// This is Angular's `linkedSignal({source, computation})` form. Signals can
/// be passed as [source]. For type inference of `S` pass the getter tear-off
/// (`source: options.call`) or give explicit type arguments
/// (`linkedSignalFrom<List<String>, String>(source: options, ...)`): the Dart
/// front end does not infer `S` through an implicit `call` tear-off.
WritableSignal<D> linkedSignalFrom<S, D>({
  required S Function() source,
  required D Function(S source, PreviousValue<S, D>? previous) computation,
  ValueEqualityFn<D>? equal,
  String? debugName,
  LinkedSignalSetter<D>? set,
}) {
  final node = _LinkedSignalImpl<S, D>(source, computation, equal, set);
  node.debugName = debugName;
  runPostProducerCreatedFn(node);
  return node;
}

final class _LinkedSignalImpl<S, D> extends LinkedSignalNode<S, D>
    implements WritableSignal<D> {
  _LinkedSignalImpl(
    super.source,
    super.computation,
    super.equal,
    this._customSet,
  );

  final LinkedSignalSetter<D>? _customSet;
  Signal<D>? _readonly;
  void Function(D value)? _rawSetFn;

  void _rawSet(D value) => linkedSignalSetFn(this, value);

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  D call() => linkedSignalGet(this);

  @override
  void set(D value) {
    final customSet = _customSet;
    if (customSet == null) {
      linkedSignalSetFn(this, value);
    } else {
      customSet(value, _rawSetFn ??= _rawSet);
    }
  }

  @override
  void update(D Function(D value) updateFn) {
    final customSet = _customSet;
    if (customSet == null) {
      linkedSignalUpdateFn(this, updateFn);
    } else {
      customSet(updateFn(untracked(call)), _rawSetFn ??= _rawSet);
    }
  }

  @override
  Signal<D> asReadonly() => _readonly ??= _ReadonlySignal<D>(this);

  @override
  String toString() {
    Object? v;
    try {
      v = untracked(call);
    } catch (e) {
      v = e;
    }
    return _describe('LinkedSignal', debugName, v);
  }
}
