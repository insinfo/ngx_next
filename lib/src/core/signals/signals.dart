/// Signals: the public reactivity API of ngx_next, mirroring `@angular/core`.
///
/// ```dart
/// final count = signal(0);
/// final doubled = computed(() => count() * 2);
/// final ref = effect((onCleanup) => print('count: ${count()}'));
/// count.set(1);
/// count.update((c) => c + 1);
/// ```
///
/// The low-level reactive graph lives in `primitives/primitives.dart`.
library;

export 'api.dart';
export 'effect.dart';
export 'primitives/equality.dart' show ValueEqualityFn, defaultEquals;
export 'primitives/linked_signal.dart' show PreviousValue;
export 'primitives/graph.dart' show setActiveConsumer, ReactiveNode;
export 'primitives/untracked.dart' show untracked;
export 'stream_interop.dart';
export 'view_consumer.dart';
