// Port of angular/packages/core/src/authoring/:
// input/input.ts, input_signal.ts, input_signal_node.ts, model/model.ts,
// model_signal.ts, output/output.ts, output_emitter_ref.ts, output_ref.ts.
//
// Usage is identical to Angular:
//   final name = input<String>('');
//   final id = input.required<int>();
//   final size = input<int, String>(0, transform: int.parse) // see inputWithTransform
//   final value = model<String>('');
//   final changed = output<int>();
import 'di/injector.dart';
import 'signals/primitives/primitives.dart';
import 'signals/signals.dart';
import 'view/view.dart' show ErrorHandler;

// ---------------------------------------------------------------------------
// Inputs
// ---------------------------------------------------------------------------

class RequiredInputError extends Error {
  RequiredInputError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A signal whose value is set by the framework from a template binding
/// (Angular's `InputSignalWithTransform<T, TransformT>`).
class InputSignalWithTransform<T, TransformT> extends ReactiveNode implements Signal<T> {
  InputSignalWithTransform._(this._transform, this._alias, this.debugNameOrNull);

  final T Function(TransformT value)? _transform;
  final String? _alias;
  final String? debugNameOrNull;

  late T _value;
  bool _hasValue = false;

  @override
  ReactiveNodeKind get kind => ReactiveNodeKind.signal;

  /// Public name of the input when aliased.
  String? get alias => _alias;

  @override
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  T call() {
    producerAccessed(this);
    if (!_hasValue) _throwRequired();
    return _value;
  }

  /// The current value without tracking, or null while a required input is
  /// unset (Angular reads `node.value`, `REQUIRED_UNSET_VALUE` as
  /// `undefined`). Used by generated code (`ControlDirectiveHost`).
  Object? get rawValue => _hasValue ? _value : null;

  Never _throwRequired() {
    final name = debugNameOrNull ?? _alias;
    throw RequiredInputError(
        'NG0950: Input${name != null ? ' "$name"' : ''} is required but no value is available yet.');
  }

  /// Applies a value from a template binding, running the transform
  /// (Angular's `applyValueToInputSignal` / `ɵɵinputTransformsFeature`).
  /// Called by generated code only.
  void applyValue(TransformT value) {
    final transform = _transform;
    final T v = transform != null ? transform(value) : value as T;
    _setInternal(v);
  }

  /// [applyValue] without a reactive consumer, as a template binding writes
  /// an input (Angular's `writeToDirectiveInput` clears the active consumer:
  /// the transform may read signals). Called by generated code only.
  void applyValueUntracked(TransformT value) {
    final previous = setActiveConsumer(null);
    try {
      applyValue(value);
    } finally {
      setActiveConsumer(previous);
    }
  }

  void _setInternal(T v) {
    if (!producerUpdatesAllowed()) {
      throw StateError('NG0600: Writing to signals is not allowed in a `computed`.');
    }
    if (_hasValue && defaultEquals(_value, v)) return;
    _value = v;
    _hasValue = true;
    signalValueChanged(this);
  }

  @override
  String toString() => '[Input Signal: ${_hasValue ? _value : '<required>'}]';
}

typedef InputSignal<T> = InputSignalWithTransform<T, T>;

/// `input()` / `input.required()`.
class InputFunction {
  const InputFunction();

  /// An optional input with an initial value.
  InputSignal<T> call<T>(T initialValue, {String? alias, String? debugName}) =>
      InputSignal<T>._(null, alias, debugName)
        .._value = initialValue
        .._hasValue = true;

  /// A required input: reading it before a value is bound throws.
  InputSignal<T> required<T>({String? alias, String? debugName}) => InputSignal<T>._(null, alias, debugName);

  /// An optional input whose bound values are converted with [transform].
  InputSignalWithTransform<T, TransformT> withTransform<T, TransformT>(T initialValue,
          {required T Function(TransformT value) transform, String? alias, String? debugName}) =>
      InputSignalWithTransform<T, TransformT>._(transform, alias, debugName)
        .._value = initialValue
        .._hasValue = true;

  /// A required input whose bound values are converted with [transform].
  InputSignalWithTransform<T, TransformT> requiredWithTransform<T, TransformT>(
          {required T Function(TransformT value) transform, String? alias, String? debugName}) =>
      InputSignalWithTransform<T, TransformT>._(transform, alias, debugName);
}

/// Declares a signal input: `final name = input<String>('');`
const InputFunction input = InputFunction();

// Common input transforms (Angular's booleanAttribute / numberAttribute).

/// `<my-cmp disabled>` → true; `"false"` → false.
bool booleanAttribute(Object? value) => value is bool ? value : value != null && '$value' != 'false';

/// Parses numbers from attributes; NaN (or [fallbackValue]) when invalid.
num numberAttribute(Object? value, [num fallbackValue = double.nan]) {
  if (value is num) return value;
  return num.tryParse('${value ?? ''}'.trim()) ?? fallbackValue;
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------

/// A subscription to an [OutputRef].
abstract class OutputRefSubscription {
  void unsubscribe();
}

/// A directive output (Angular's `OutputRef`).
abstract class OutputRef<T> {
  OutputRefSubscription subscribe(void Function(T value) callback);
}

class _Subscription implements OutputRefSubscription {
  _Subscription(this._fn);
  final void Function() _fn;
  @override
  void unsubscribe() => _fn();
}

/// Port of `OutputEmitterRef`. Must be created in an injection context
/// (field initializer of a component/directive): it is torn down with its
/// owner's `DestroyRef`.
class OutputEmitterRef<T> implements OutputRef<T> {
  OutputEmitterRef()
      : _errorHandler = inject<ErrorHandler?>(ErrorHandler, optional: true),
        destroyRef = inject<DestroyRef>(DestroyRef) {
    destroyRef.onDestroy(() {
      _destroyed = true;
      _listeners = null;
    });
  }

  final ErrorHandler? _errorHandler;
  final DestroyRef destroyRef;
  bool _destroyed = false;
  List<void Function(T)?>? _listeners;
  bool _isEmitting = false;
  bool _hasNullListeners = false;

  @override
  OutputRefSubscription subscribe(void Function(T value) callback) {
    if (_destroyed) {
      throw StateError('NG0953: Unexpected subscription to destroyed `OutputRef`. '
          'The owning directive/component is destroyed.');
    }
    (_listeners ??= []).add(callback);
    return _Subscription(() {
      final listeners = _listeners;
      final index = listeners == null ? -1 : listeners.indexOf(callback);
      if (index > -1) {
        if (_isEmitting) {
          _hasNullListeners = true;
          listeners![index] = null;
        } else {
          listeners!.removeAt(index);
        }
      }
    });
  }

  void emit(T value) {
    if (_destroyed) {
      // ignore: avoid_print
      print('NG0953: Unexpected emit for destroyed `OutputRef`. The owning directive/component is destroyed.');
      return;
    }
    final listeners = _listeners;
    if (listeners == null) return;
    _isEmitting = true;
    final previousConsumer = setActiveConsumer(null);
    try {
      for (var i = 0; i < listeners.length; i++) {
        final listenerFn = listeners[i];
        if (listenerFn == null) continue;
        try {
          listenerFn(value);
        } catch (err, st) {
          final h = _errorHandler;
          if (h == null) rethrow;
          h.handleError(err, st);
        }
      }
    } finally {
      if (_hasNullListeners) {
        _hasNullListeners = false;
        _listeners?.removeWhere((l) => l == null);
      }
      setActiveConsumer(previousConsumer);
      _isEmitting = false;
    }
  }
}

/// Declares an output: `final changed = output<int>();`
OutputEmitterRef<T> output<T>({String? alias}) => OutputEmitterRef<T>();

/// Exposes a Stream as an output (Angular's `outputFromObservable`).
OutputRef<T> outputFromStream<T>(Stream<T> stream) => _StreamOutputRef<T>(stream, inject<DestroyRef>(DestroyRef));

class _StreamOutputRef<T> implements OutputRef<T> {
  _StreamOutputRef(this._stream, DestroyRef destroyRef) {
    destroyRef.onDestroy(() => _destroyed = true);
  }
  final Stream<T> _stream;
  bool _destroyed = false;

  @override
  OutputRefSubscription subscribe(void Function(T value) callback) {
    if (_destroyed) {
      throw StateError('NG0953: Unexpected subscription to destroyed `OutputRef`. '
          'The owning directive/component is destroyed.');
    }
    final sub = _stream.listen(callback);
    return _Subscription(sub.cancel);
  }
}

// ---------------------------------------------------------------------------
// Model inputs
// ---------------------------------------------------------------------------

/// Two-way bindable input (Angular's `ModelSignal`): an input, a writable
/// signal and an output (`<name>Change`) at once.
class ModelSignal<T> extends InputSignalWithTransform<T, T> implements WritableSignal<T>, OutputRef<T> {
  ModelSignal._(String? alias, String? debugName)
      : _emitter = OutputEmitterRef<T>(),
        super._(null, alias, debugName);

  final OutputEmitterRef<T> _emitter;

  @override
  void set(T newValue) {
    if (_hasValue && defaultEquals(_value, newValue)) return;
    _setInternal(newValue);
    _emitter.emit(newValue);
  }

  @override
  void update(T Function(T value) updateFn) {
    if (!_hasValue) _throwModelUnset();
    set(updateFn(_value));
  }

  Never _throwModelUnset() =>
      throw RequiredInputError('NG0952: Model is required but no value is available yet.');

  @override
  Signal<T> asReadonly() => computed(call);

  @override
  OutputRefSubscription subscribe(void Function(T value) callback) => _emitter.subscribe(callback);

  DestroyRef get destroyRef => _emitter.destroyRef;

  @override
  String toString() => '[Model Signal: ${_hasValue ? _value : '<required>'}]';
}

/// `model()` / `model.required()`.
class ModelFunction {
  const ModelFunction();

  ModelSignal<T> call<T>(T initialValue, {String? alias, String? debugName}) =>
      ModelSignal<T>._(alias, debugName)
        .._value = initialValue
        .._hasValue = true;

  ModelSignal<T> required<T>({String? alias, String? debugName}) => ModelSignal<T>._(alias, debugName);
}

/// Declares a two-way input: `final value = model<String>('');`
const ModelFunction model = ModelFunction();
