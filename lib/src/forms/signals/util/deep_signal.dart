// Port of angular/packages/forms/signals/src/util/deep_signal.ts.
import '../../../core/signals/signals.dart';
import 'type_guards.dart';

/// Per-object tracking identities of array items (Angular stamps a private
/// `Symbol` property on each item object; a Dart `Map` cannot carry extra
/// properties, so identities live in an [Expando]). The inner map is keyed by
/// the owning structure's identity token.
final Expando<Map<Object, Object>> trackingIdentities = Expando<Map<Object, Object>>('ngxFieldIdentity');

/// Copies the tracking identities of [from] to [to] (JavaScript object spread
/// copies own symbol properties, so Angular keeps item identity across the
/// immutable updates made by [deepSignal]).
void copyTrackingIdentities(Object from, Object to) {
  final ids = trackingIdentities[from];
  if (ids != null) trackingIdentities[to] = Map<Object, Object>.of(ids);
}

/// A writable signal of the property [prop] of the object held by [source].
/// Writes produce an updated copy of the parent value.
WritableSignal<Object?> deepSignal(WritableSignal<Object?> source, Signal<String> prop) => _DeepSignal(source, prop);

final class _DeepSignal implements WritableSignal<Object?> {
  _DeepSignal(this._source, this._prop) {
    _read = computed<Object?>(() => readProperty(_source(), _prop()));
  }

  final WritableSignal<Object?> _source;
  final Signal<String> _prop;
  late final Signal<Object?> _read;

  @override
  @pragma('vm:prefer-inline')
  Object? call() => _read();

  @override
  void set(Object? value) {
    if (objectIs(untracked(_read), value)) return;
    final key = _prop();
    // `set` (not `update(fn)`): the source may be a user signal with a more
    // specific runtime type, which would reject an `Object? Function(Object?)`.
    _source.set(valueForWrite(untracked(_source), value, key));
  }

  @override
  void update(Object? Function(Object? value) updateFn) => set(updateFn(untracked(_read)));

  @override
  Signal<Object?> asReadonly() => this;

  @override
  String toString() => '[DeepSignal: ${untracked(_read)}]';
}

/// Reads `value[key]` for a `Map` or `List` parent value.
Object? readProperty(Object? value, String key) {
  if (value is List) {
    final i = int.tryParse(key);
    return i == null || i < 0 || i >= value.length ? null : value[i];
  }
  if (value is Map) return value[key];
  throw StateError("Cannot read property '$key' of $value");
}

/// Returns a copy of [sourceValue] with [prop] set to [newPropValue].
Object valueForWrite(Object? sourceValue, Object? newPropValue, String prop) {
  if (sourceValue is List) {
    // `toList()` keeps the runtime element type of the list.
    final newValue = sourceValue.toList();
    final i = int.parse(prop);
    if (i == newValue.length) {
      newValue.add(newPropValue);
    } else {
      newValue[i] = newPropValue;
    }
    copyTrackingIdentities(sourceValue, newValue);
    return newValue;
  }
  final newValue = Map<String, Object?>.of((sourceValue as Map?)?.cast<String, Object?>() ?? const {});
  newValue[prop] = newPropValue;
  if (sourceValue != null) copyTrackingIdentities(sourceValue, newValue);
  return newValue;
}
