// benchmark/runtime/suite.dart for classic AngularDart: the same benchmarks,
// setups, warm-up and timed runs.
//
// Each run bootstraps the component with `runApp` (a new injector, NgZone
// and ApplicationRef) on a fresh host element. The timed part is
// `zone.run(op)`: the state change runs inside the app's NgZone, and when
// the zone's turn ends NgZone emits `onMicrotaskEmpty` synchronously and
// ApplicationRef runs `tick()` (change detection), as after a click handler
// of the original apps. (`ApplicationRef.tick()` itself is `@protected` in
// AngularDart.)
import 'package:ngdart/angular.dart';
import 'package:web/web.dart' as web;

import 'components.dart';
import 'components.template.dart' as ng;

/// Timings of one benchmark, in milliseconds.
class BenchResult {
  BenchResult(this.name, this.samples);
  final String name;
  final List<double> samples;

  double get min => samples.reduce((a, b) => a < b ? a : b);

  double get mean => samples.reduce((a, b) => a + b) / samples.length;

  double get median {
    final sorted = List<double>.of(samples)..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  Map<String, Object> toJson() => {'name': name, 'median': median, 'mean': mean, 'min': min, 'samples': samples};
}

/// One benchmark: [setUp] prepares the component (untimed), [op] is timed.
class _Bench<C extends Object> {
  _Bench(this.name, this.factory, this.op, {this.setUp, this.check});
  final String name;
  final ComponentFactory<C> factory;
  final void Function(C component, NgZone zone)? setUp;
  final void Function(C component) op;

  /// Verifies the DOM after the first run (that change detection ran
  /// synchronously inside the timed part).
  final void Function(web.Element host)? check;

  Future<double> runOnce({required bool verify}) async {
    web.document.body!.appendChild(web.document.createElement(factory.selector));
    final ref = runApp(factory);
    final appRef = ref.injector.provideType<ApplicationRef>(ApplicationRef);
    final zone = ref.injector.provideType<NgZone>(NgZone);
    final component = ref.instance;
    setUp?.call(component, zone);
    final sw = Stopwatch()..start();
    zone.run(() => op(component));
    sw.stop();
    if (verify) check?.call(web.document.querySelector(factory.selector)!);
    ref.destroy();
    appRef.dispose();
    // Lets scheduled work of the destroyed app settle between runs.
    await Future<void>.delayed(Duration.zero);
    return sw.elapsedMicroseconds / 1000;
  }
}

/// Tree depth of the `tree` benchmarks (as benchmark/runtime/suite.dart).
const int treeDepth = 10;

/// Size of the `largetable` benchmarks (Angular's defaults: 200 x 40).
const int tableRows = 200;
const int tableCols = 40;

void Function(web.Element) _count(String selector, int expected) => (host) {
      final n = host.querySelectorAll(selector).length;
      if (n != expected) throw StateError('Expected $expected "$selector" elements after the timed run, found $n');
    };

List<_Bench<Object>> _benchmarks() => [
      // js-framework-benchmark (keyed) operations.
      _Bench<JsBenchmarkApp>('create 1k rows', ng.JsBenchmarkAppNgFactory, (c) => c.run(),
          check: _count('tbody tr', 1000)),
      _Bench<JsBenchmarkApp>('replace all 1k rows', ng.JsBenchmarkAppNgFactory, (c) => c.run(),
          setUp: (c, zone) => zone.run(c.run), check: _count('tbody tr', 1000)),
      _Bench<JsBenchmarkApp>('partial update (every 10th of 1k)', ng.JsBenchmarkAppNgFactory, (c) => c.update(),
          setUp: (c, zone) => zone.run(c.run), check: (host) {
        final label = host.querySelector('tbody tr td:nth-child(2) a')!.textContent!;
        if (!label.endsWith(' !!!')) throw StateError('Row 1 not updated: "$label"');
      }),
      _Bench<JsBenchmarkApp>('select row', ng.JsBenchmarkAppNgFactory, (c) => c.select(c.data[1].id),
          setUp: (c, zone) => zone.run(c.run), check: _count('tr.danger', 1)),
      _Bench<JsBenchmarkApp>('swap rows', ng.JsBenchmarkAppNgFactory, (c) => c.swapRows(),
          setUp: (c, zone) => zone.run(c.run), check: _count('tbody tr', 1000)),
      _Bench<JsBenchmarkApp>('remove row', ng.JsBenchmarkAppNgFactory, (c) => c.delete(c.data[3].id),
          setUp: (c, zone) => zone.run(c.run), check: _count('tbody tr', 999)),
      _Bench<JsBenchmarkApp>('create 10k rows', ng.JsBenchmarkAppNgFactory, (c) => c.runLots(),
          check: _count('tbody tr', 10000)),
      _Bench<JsBenchmarkApp>('append 1k rows to 10k', ng.JsBenchmarkAppNgFactory, (c) => c.add(),
          setUp: (c, zone) => zone.run(c.runLots), check: _count('tbody tr', 11000)),
      _Bench<JsBenchmarkApp>('clear 1k rows', ng.JsBenchmarkAppNgFactory, (c) => c.clear(),
          setUp: (c, zone) => zone.run(c.run), check: _count('tbody tr', 0)),
      _Bench<JsBenchmarkApp>('clear 10k rows', ng.JsBenchmarkAppNgFactory, (c) => c.clear(),
          setUp: (c, zone) => zone.run(c.runLots), check: _count('tbody tr', 0)),
      // Angular's tree benchmark.
      _Bench<TreeRoot>('tree: create (${treeSize(treeDepth)} nodes)', ng.TreeRootNgFactory,
          (c) => c.data = buildTree(treeDepth, _treeValues1),
          check: _count('span', treeSize(treeDepth))),
      _Bench<TreeRoot>('tree: update values', ng.TreeRootNgFactory, (c) => c.data = buildTree(treeDepth, _treeValues2),
          setUp: (c, zone) => zone.run(() => c.data = buildTree(treeDepth, _treeValues1)), check: (host) {
        final text = host.querySelector('span')!.textContent!.trim();
        if (text != 'a') throw StateError('Tree not updated: "$text"');
      }),
      _Bench<TreeRoot>('tree: destroy', ng.TreeRootNgFactory, (c) => c.data = null,
          setUp: (c, zone) => zone.run(() => c.data = buildTree(treeDepth, _treeValues1)), check: _count('span', 0)),
      _Bench<TreeRoot>('tree: detect changes (no change)', ng.TreeRootNgFactory, (c) {},
          setUp: (c, zone) => zone.run(() => c.data = buildTree(treeDepth, _treeValues1)),
          check: _count('span', treeSize(treeDepth))),
      // Angular's largetable benchmark.
      _Bench<LargeTableComponent>('largetable: create ($tableRows x $tableCols)', ng.LargeTableComponentNgFactory,
          (c) => c.data = buildTable(tableRows, tableCols, 'A'),
          check: _count('td', tableRows * tableCols)),
      _Bench<LargeTableComponent>('largetable: update', ng.LargeTableComponentNgFactory,
          (c) => c.data = buildTable(tableRows, tableCols, 'B'),
          setUp: (c, zone) => zone.run(() => c.data = buildTable(tableRows, tableCols, 'A')), check: (host) {
        final text = host.querySelector('td')!.textContent!;
        if (text != 'B0/0') throw StateError('Table not updated: "$text"');
      }),
      _Bench<LargeTableComponent>('largetable: destroy', ng.LargeTableComponentNgFactory, (c) => c.data = const [],
          setUp: (c, zone) => zone.run(() => c.data = buildTable(tableRows, tableCols, 'A')), check: _count('td', 0)),
    ];

const _treeValues1 = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K'];
const _treeValues2 = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k'];

/// Runs every benchmark [warmup] times untimed, then [iterations] times
/// timed, each run in a fresh application. [filter] selects benchmarks by
/// substring. [log] receives one line per benchmark.
Future<List<BenchResult>> runSuite(
    {int warmup = 5, int iterations = 15, String? filter, void Function(String line)? log}) async {
  final results = <BenchResult>[];
  for (final bench in _benchmarks()) {
    if (filter != null && !bench.name.contains(filter)) continue;
    final samples = <double>[];
    for (var i = 0; i < warmup + iterations; i++) {
      final ms = await bench.runOnce(verify: i == 0);
      if (i >= warmup) samples.add(ms);
    }
    final result = BenchResult(bench.name, samples);
    results.add(result);
    log?.call('${result.name.padRight(40)} median ${result.median.toStringAsFixed(2).padLeft(8)} ms');
  }
  return results;
}
