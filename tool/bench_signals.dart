// Micro-benchmarks for ngx_next signals.
//
//   dart run tool/bench_signals.dart
//   dart compile exe tool/bench_signals.dart -o /tmp/bench && /tmp/bench
//
// Prints ops/sec for each scenario (best of several runs after warm-up).
import 'package:ngx_next/src/core/signals/primitives/primitives.dart'
    show createWatch;
import 'package:ngx_next/src/core/signals/signals.dart';

int _sink = 0;

/// Runs [body] (which performs [ops] operations) several times and prints the
/// best throughput.
void bench(String name, int ops, void Function() body) {
  // Warm-up.
  for (var i = 0; i < 3; i++) {
    body();
  }
  var best = Duration(days: 1);
  for (var i = 0; i < 5; i++) {
    final sw = Stopwatch()..start();
    body();
    sw.stop();
    if (sw.elapsed < best) best = sw.elapsed;
  }
  final us = best.inMicroseconds == 0 ? 1 : best.inMicroseconds;
  final opsPerSec = ops * 1e6 / us;
  print('${name.padRight(52)} ${_fmt(opsPerSec).padLeft(12)} ops/s'
      '   (${(us / 1000).toStringAsFixed(2)} ms / $ops ops)');
}

String _fmt(double v) {
  if (v >= 1e9) return '${(v / 1e9).toStringAsFixed(2)}G';
  if (v >= 1e6) return '${(v / 1e6).toStringAsFixed(2)}M';
  if (v >= 1e3) return '${(v / 1e3).toStringAsFixed(2)}K';
  return v.toStringAsFixed(0);
}

void main() {
  const n = 1000000;

  // 1. Signal reads outside a reactive context.
  final s = signal(1);
  bench('signal read (untracked context)', n, () {
    var acc = 0;
    for (var i = 0; i < n; i++) {
      acc += s();
    }
    _sink += acc;
  });

  // 2. Signal writes with no consumers.
  final w = signal(0);
  bench('signal write (no consumers)', n, () {
    for (var i = 0; i < n; i++) {
      w.set(i);
    }
  });

  // 3. Signal writes with a live consumer (view consumer notified each time).
  final live = signal(0);
  final view = ReactiveViewConsumer(() => _sink++);
  bench('signal write + notify live view consumer', n, () {
    for (var i = 0; i < n; i++) {
      live.set(i);
      view.run(live.call); // re-subscribe (clean) so the next write notifies
    }
  });

  // 4. Reads inside a reactive context (1000 distinct signals per run).
  final many = List<WritableSignal<int>>.generate(1000, signal);
  final tracker = ReactiveViewConsumer(() {});
  bench('tracked reads (view run over 1000 signals)', n, () {
    for (var r = 0; r < n ~/ 1000; r++) {
      tracker.run(() {
        var acc = 0;
        for (var i = 0; i < many.length; i++) {
          acc += many[i]();
        }
        _sink += acc;
      });
    }
  });

  // 5. Cached computed read (clean, non-live).
  final base = signal(2);
  final cached = computed(() => base() * 2);
  bench('computed read (memoized, non-live)', n, () {
    var acc = 0;
    for (var i = 0; i < n; i++) {
      acc += cached();
    }
    _sink += acc;
  });

  // 6. 1000-node computed chain, non-live: set source + read tail.
  const chainLength = 1000;
  const chainIters = 1000;
  final head = signal(0);
  Signal<int> tail = head;
  for (var i = 0; i < chainLength; i++) {
    final prev = tail;
    tail = computed(() => prev() + 1);
  }
  final chainTail = tail;
  bench('1000-node computed chain (non-live), node updates',
      chainLength * chainIters, () {
    for (var i = 0; i < chainIters; i++) {
      head.set(head() + 1);
      _sink += chainTail();
    }
  });

  // 7. Same chain, live (watched by an effect-like watch).
  final liveHead = signal(0);
  Signal<int> liveTail = liveHead;
  for (var i = 0; i < chainLength; i++) {
    final prev = liveTail;
    liveTail = computed(() => prev() + 1);
  }
  final liveChainTail = liveTail;
  final watch = createWatch((_) => _sink += liveChainTail(), (_) {}, false);
  watch.run();
  bench('1000-node computed chain (live/watched), node updates',
      chainLength * chainIters, () {
    for (var i = 0; i < chainIters; i++) {
      liveHead.set(liveHead() + 1);
      watch.run();
    }
  });
  watch.destroy();

  // 8. Wide fan-out / fan-in diamond: 1 source -> 1000 computeds -> 1 sum.
  final root = signal(0);
  final fan = List<Signal<int>>.generate(
      1000, (i) => computed(() => root() + i));
  final sum = computed(() {
    var acc = 0;
    for (var i = 0; i < fan.length; i++) {
      acc += fan[i]();
    }
    return acc;
  });
  bench('fan-out 1000 + fan-in sum, node updates', 1000 * 1000, () {
    for (var i = 0; i < 1000; i++) {
      root.set(i + 1 + root());
      _sink += sum();
    }
  });

  // 9. Creation cost.
  bench('create signal + computed pair', n ~/ 10, () {
    for (var i = 0; i < n ~/ 10; i++) {
      final a = signal(i);
      final b = computed(() => a() + 1);
      _sink += b();
    }
  });

  if (_sink == 42) print('');
}
