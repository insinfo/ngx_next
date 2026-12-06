// The runtime benchmark suite, shared by the VM (server renderer) and the
// browser (DOM renderer) entry points.
//
// Each benchmark mounts its component in a fresh application, runs an
// untimed setup, then times one operation: the state mutation followed by
// a synchronous `ApplicationRef.tick()`, i.e. the scripting and DOM
// mutation work of the operation. Browser layout and paint are not
// included (js-framework-benchmark measures them through Chrome traces).
import 'package:ngx_next/core.dart';

import 'components.ngx.dart';

/// What a platform provides to the suite.
abstract class BenchPlatform {
  /// Name of the platform in the report (`vm`, `dart2js`, `dart2wasm`).
  String get name;

  /// Creates an application (with its renderer) for one benchmark run.
  Future<ApplicationRef> createApp();

  /// Creates a detached host element named [tag] in the app's document.
  Object createHost(ApplicationRef app, String tag);

  /// Removes [host] from the document after a run.
  void removeHost(ApplicationRef app, Object host);
}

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
class _Bench<C> {
  _Bench(this.name, this.def, this.tag, this.op, {this.setUp});
  final String name;
  final ComponentDef<C> def;
  final String tag;
  final void Function(C component, ApplicationRef app)? setUp;
  final void Function(C component) op;

  /// Runs the benchmark once in a fresh application; returns the time of
  /// [op] and the tick that follows, in milliseconds.
  Future<double> runOnce(BenchPlatform platform) async {
    final app = await platform.createApp();
    final host = platform.createHost(app, tag);
    final ref = app.bootstrap(def, hostElement: host);
    final component = ref.instance;
    setUp?.call(component, app);
    final sw = Stopwatch()..start();
    op(component);
    app.tick();
    sw.stop();
    ref.destroy();
    app.destroy();
    platform.removeHost(app, host);
    // Lets scheduled work of the destroyed app settle between runs.
    await Future<void>.delayed(Duration.zero);
    return sw.elapsedMicroseconds / 1000;
  }
}

/// Tree depth of the `tree` benchmarks (Angular's default `depth` URL
/// parameter of the tree benchmark is 9: 1023 nodes; 10 gives 2047).
const int treeDepth = 10;

/// Size of the `largetable` benchmarks (Angular's defaults: 200 x 40).
const int tableRows = 200;
const int tableCols = 40;

List<_Bench<Object?>> _benchmarks() => [
      // js-framework-benchmark (keyed) operations.
      _Bench<JsBenchmarkApp>('create 1k rows', JsBenchmarkAppNgDef, 'js-bench', (c) => c.run()),
      _Bench<JsBenchmarkApp>('replace all 1k rows', JsBenchmarkAppNgDef, 'js-bench', (c) => c.run(),
          setUp: (c, app) => _apply(app, c.run)),
      _Bench<JsBenchmarkApp>('partial update (every 10th of 1k)', JsBenchmarkAppNgDef, 'js-bench', (c) => c.update(),
          setUp: (c, app) => _apply(app, c.run)),
      _Bench<JsBenchmarkApp>('select row', JsBenchmarkAppNgDef, 'js-bench', (c) => c.select(c.data[1].id),
          setUp: (c, app) => _apply(app, c.run)),
      _Bench<JsBenchmarkApp>('swap rows', JsBenchmarkAppNgDef, 'js-bench', (c) => c.swapRows(),
          setUp: (c, app) => _apply(app, c.run)),
      _Bench<JsBenchmarkApp>('remove row', JsBenchmarkAppNgDef, 'js-bench', (c) => c.delete(c.data[3].id),
          setUp: (c, app) => _apply(app, c.run)),
      _Bench<JsBenchmarkApp>('create 10k rows', JsBenchmarkAppNgDef, 'js-bench', (c) => c.runLots()),
      _Bench<JsBenchmarkApp>('append 1k rows to 10k', JsBenchmarkAppNgDef, 'js-bench', (c) => c.add(),
          setUp: (c, app) => _apply(app, c.runLots)),
      _Bench<JsBenchmarkApp>('clear 1k rows', JsBenchmarkAppNgDef, 'js-bench', (c) => c.clear(),
          setUp: (c, app) => _apply(app, c.run)),
      _Bench<JsBenchmarkApp>('clear 10k rows', JsBenchmarkAppNgDef, 'js-bench', (c) => c.clear(),
          setUp: (c, app) => _apply(app, c.runLots)),
      // Angular's tree benchmark.
      _Bench<TreeRoot>('tree: create (${treeSize(treeDepth)} nodes)', TreeRootNgDef, 'tree-root',
          (c) => c.data = buildTree(treeDepth, _treeValues1)),
      _Bench<TreeRoot>('tree: update values', TreeRootNgDef, 'tree-root',
          (c) => c.data = buildTree(treeDepth, _treeValues2),
          setUp: (c, app) => _apply(app, () => c.data = buildTree(treeDepth, _treeValues1))),
      _Bench<TreeRoot>('tree: destroy', TreeRootNgDef, 'tree-root', (c) => c.data = null,
          setUp: (c, app) => _apply(app, () => c.data = buildTree(treeDepth, _treeValues1))),
      _Bench<TreeRoot>('tree: detect changes (no change)', TreeRootNgDef, 'tree-root', (c) {},
          setUp: (c, app) => _apply(app, () => c.data = buildTree(treeDepth, _treeValues1))),
      // Angular's largetable benchmark.
      _Bench<LargeTableComponent>('largetable: create ($tableRows x $tableCols)', LargeTableComponentNgDef,
          'largetable', (c) => c.data = buildTable(tableRows, tableCols, 'A')),
      _Bench<LargeTableComponent>('largetable: update', LargeTableComponentNgDef, 'largetable',
          (c) => c.data = buildTable(tableRows, tableCols, 'B'),
          setUp: (c, app) => _apply(app, () => c.data = buildTable(tableRows, tableCols, 'A'))),
      _Bench<LargeTableComponent>('largetable: destroy', LargeTableComponentNgDef, 'largetable',
          (c) => c.data = const [],
          setUp: (c, app) => _apply(app, () => c.data = buildTable(tableRows, tableCols, 'A'))),
    ];

const _treeValues1 = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K'];
const _treeValues2 = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k'];

void _apply(ApplicationRef app, void Function() change) {
  change();
  app.tick();
}

/// Runs every benchmark [warmup] times untimed, then [iterations] times
/// timed, each run in a fresh application. [filter] selects benchmarks by
/// substring. [log] receives one line per benchmark.
Future<List<BenchResult>> runSuite(BenchPlatform platform,
    {int warmup = 5, int iterations = 15, String? filter, void Function(String line)? log}) async {
  final results = <BenchResult>[];
  for (final bench in _benchmarks()) {
    if (filter != null && !bench.name.contains(filter)) continue;
    final samples = <double>[];
    for (var i = 0; i < warmup + iterations; i++) {
      final ms = await bench.runOnce(platform);
      if (i >= warmup) samples.add(ms);
    }
    final result = BenchResult(bench.name, samples);
    results.add(result);
    log?.call(formatResult(result));
  }
  return results;
}

/// One report line: `name  median  mean  min` (ms).
String formatResult(BenchResult r) => '${r.name.padRight(40)} '
    'median ${r.median.toStringAsFixed(2).padLeft(8)} ms  '
    'mean ${r.mean.toStringAsFixed(2).padLeft(8)} ms  '
    'min ${r.min.toStringAsFixed(2).padLeft(8)} ms';
