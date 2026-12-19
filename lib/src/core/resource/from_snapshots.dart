// Port of angular/packages/core/src/resource/from_snapshots.ts.
import '../signals/signals.dart';
import 'resource.dart';

/// Creates a [Resource] driven by a source of [ResourceSnapshot]s.
///
/// [source] is a signal (passed as is) or a function, wrapped in a
/// `computed` (Angular's `isSignal(source) ? source : computed(source)`).
Resource<T> resourceFromSnapshots<T>(Object source) {
  if (source is Signal<ResourceSnapshot<T>>) return _SnapshotResource<T>(source);
  if (source is ResourceSnapshot<T> Function()) {
    return _SnapshotResource<T>(computed<ResourceSnapshot<T>>(source));
  }
  throw ArgumentError.value(source, 'source', 'Expected a Signal<ResourceSnapshot<$T>> or a function returning one');
}

final class _SnapshotResource<T> implements GenericResource<T> {
  _SnapshotResource(this.snapshot) {
    value = computed<T>(() => switch (snapshot()) {
          ResourceValueSnapshot<T>(:final value) => value,
          ResourceErrorSnapshot<T>(:final error) => throw ResourceValueError(error),
        });
    status = computed<ResourceStatus>(() => snapshot().status);
    error = computed<Object?>(() => switch (snapshot()) {
          ResourceErrorSnapshot<T>(:final error) => error,
          ResourceValueSnapshot<T>() => null,
        });
    isLoading = computed<bool>(() {
      final s = snapshot().status;
      return s == ResourceStatus.loading || s == ResourceStatus.reloading;
    });
    _isValueDefined = computed<bool>(() => switch (snapshot()) {
          ResourceValueSnapshot<T>(:final value) => value != null,
          ResourceErrorSnapshot<T>() => false,
        });
  }

  @override
  final Signal<ResourceSnapshot<T>> snapshot;
  @override
  late final Signal<T> value;
  @override
  late final Signal<ResourceStatus> status;
  @override
  late final Signal<Object?> error;
  @override
  late final Signal<bool> isLoading;
  late final Signal<bool> _isValueDefined;

  @override
  bool hasValue() => _isValueDefined();

  @override
  R withValueType<R>(R Function<V>(Resource<V> resource) fn) => fn<T>(this);
}
