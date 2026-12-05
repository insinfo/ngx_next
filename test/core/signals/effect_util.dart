// Port of angular/packages/core/test/signals/effect_util.ts: a `Watch`-based
// testing effect with a manually flushed queue.
import 'dart:collection';

import 'package:ngx_next/src/core/signals/primitives/primitives.dart';

final LinkedHashSet<Watch> _queue = LinkedHashSet<Watch>();

/// Emulates the `effect` API on top of `createWatch`. Returns a destroy fn.
void Function() testingEffect(
  void Function(WatchCleanupRegisterFn onCleanup) effectFn,
) {
  final w = createWatch(effectFn, _queue.add, true);
  // Effects start dirty.
  w.notify();
  return () {
    _queue.remove(w);
    w.destroy();
  };
}

void flushEffects() {
  while (_queue.isNotEmpty) {
    final watch = _queue.first;
    _queue.remove(watch);
    watch.run();
  }
}

void resetEffects() => _queue.clear();
