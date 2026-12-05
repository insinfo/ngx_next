/// Port of `@angular/core/primitives/signals/src/untracked.ts`.
library;

import 'graph.dart';

/// Execute an arbitrary function in a non-reactive (non-tracking) context.
/// The executed function can, optionally, return a value.
T untracked<T>(T Function() nonReactiveReadsFn) {
  final prevConsumer = setActiveConsumer(null);
  try {
    return nonReactiveReadsFn();
  } finally {
    setActiveConsumer(prevConsumer);
  }
}
