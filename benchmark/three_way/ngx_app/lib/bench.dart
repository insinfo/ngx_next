// The benchmark harness of benchmark/three_way, ngx_next side (the Angular
// side is angular_app/src/bench.ts, the same steps). It publishes
// `window.threeWay`, which three_way.dart drives through the Chrome DevTools
// Protocol:
//
// * `threeWay.info()`: "<framework> <prod|dev>";
// * `threeWay.names()`: the benchmark names;
// * `threeWay.run(name, warmup, iterations)`: runs one benchmark `warmup`
//   times untimed, then `iterations` times timed; resolves to the timed
//   samples, `iterations` "script" durations then `iterations` "total"
//   durations, in milliseconds.
//
// Each run, in a fresh application (`createApplication`):
//
// 1. bootstrap the component on a new host element;
// 2. untimed setup (for example 1k rows before "swap rows"), then force
//    style and layout, and a full GC when Chrome exposes `gc()`;
// 3. timed "script": the state change, `markForCheck()` on the component and
//    a synchronous `ApplicationRef.tick()`;
// 4. timed "total": script plus the forced style recalculation and layout
//    (reading `document.body.offsetHeight`); no paint.
//
// After the first run of each benchmark the DOM is checked (row, cell or node
// counts, updated text), which proves the timed tick rendered the change.
import 'dart:js_interop';

import 'package:ngx_next/browser.dart';
import 'package:ngx_next/core.dart';
import 'package:web/web.dart' as web;

import 'components.ngx.dart';

/// `window.gc`, with `--js-flags=--expose-gc`.
@JS('gc')
external JSFunction? get _gcFunction;

/// `window.threeWay`.
@JS('threeWay')
external set threeWayApi(ThreeWayApi api);

extension type ThreeWayApi._(JSObject _) implements JSObject {
  external factory ThreeWayApi({JSFunction info, JSFunction names, JSFunction run});
}

class _Bench<C extends Object> {
  _Bench(this.name, this.def, this.tag, this.cdr, this.op, {this.setUp, this.check});
  final String name;
  final ComponentDef<C> def;
  final String tag;
  final ChangeDetectorRef Function(C c) cdr;
  final void Function(C c) op;
  final void Function(C c)? setUp;
  final void Function(web.Element host)? check;

  void _apply(ApplicationRef app, C c, void Function(C c) change) {
    change(c);
    cdr(c).markForCheck();
    app.tick();
  }

  Future<void> runOnce(bool verify, List<double> out) async {
    final host = web.document.body!.appendChild(web.document.createElement(tag)) as web.Element;
    final app = await createApplication();
    final ref = app.bootstrap(def, hostElement: host);
    final c = ref.instance;
    final setUp = this.setUp;
    if (setUp != null) _apply(app, c, setUp);
    _forceLayout();
    _gc();
    final start = web.window.performance.now();
    op(c);
    cdr(c).markForCheck();
    app.tick();
    final script = web.window.performance.now();
    _forceLayout();
    final total = web.window.performance.now();
    final check = this.check;
    if (verify && check != null) check(host);
    ref.destroy();
    app.destroy();
    host.remove();
    out
      ..add(script - start)
      ..add(total - start);
    // Lets scheduled work of the destroyed app settle between runs.
    await Future<void>.delayed(Duration.zero);
  }
}

num _layoutSink = 0;

void _forceLayout() {
  _layoutSink += web.document.body!.offsetHeight;
}

void _gc() {
  final f = _gcFunction;
  if (f != null) f.callAsFunction();
}

const int _treeDepth = 10;
const int _tableRows = 200;
const int _tableCols = 40;
const _treeValues1 = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K'];
const _treeValues2 = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k'];

void Function(web.Element host) _count(String selector, int expected) => (host) {
      final n = host.querySelectorAll(selector).length;
      if (n != expected) {
        throw StateError('Expected $expected "$selector" elements after the timed run, found $n');
      }
    };

void Function(web.Element host) _text(String selector, bool Function(String text) expected) => (host) {
      final t = (host.querySelector(selector)?.textContent ?? '').trim();
      if (!expected(t)) throw StateError('Unexpected text of "$selector" after the timed run: "$t"');
    };

_Bench<JsBenchmarkApp> _rows(String name, void Function(JsBenchmarkApp c) op,
        {void Function(JsBenchmarkApp c)? setUp, void Function(web.Element host)? check}) =>
    _Bench<JsBenchmarkApp>(name, JsBenchmarkAppNgDef, 'js-bench', (c) => c.cdr, op, setUp: setUp, check: check);

_Bench<TreeRoot> _tree(String name, void Function(TreeRoot c) op,
        {void Function(TreeRoot c)? setUp, void Function(web.Element host)? check}) =>
    _Bench<TreeRoot>(name, TreeRootNgDef, 'tree-root', (c) => c.cdr, op, setUp: setUp, check: check);

_Bench<LargeTableComponent> _table(String name, void Function(LargeTableComponent c) op,
        {void Function(LargeTableComponent c)? setUp, void Function(web.Element host)? check}) =>
    _Bench<LargeTableComponent>(name, LargeTableComponentNgDef, 'largetable', (c) => c.cdr, op,
        setUp: setUp, check: check);

List<_Bench<Object>> _benchmarks() => [
      // js-framework-benchmark (keyed).
      _rows('create 1k rows', (c) => c.run(), check: _count('tbody tr', 1000)),
      _rows('replace all 1k rows', (c) => c.run(), setUp: (c) => c.run(), check: _text('tbody tr td', (t) => t == '1001')),
      _rows('partial update (every 10th of 1k)', (c) => c.update(),
          setUp: (c) => c.run(), check: _text('tbody tr td:nth-child(2) a', (t) => t.endsWith(' !!!'))),
      _rows('select row', (c) => c.select(c.data[1].id), setUp: (c) => c.run(), check: _count('tr.danger', 1)),
      _rows('swap rows', (c) => c.swapRows(),
          setUp: (c) => c.run(), check: _text('tbody tr:nth-child(2) td', (t) => t == '999')),
      _rows('remove row', (c) => c.delete(c.data[3].id), setUp: (c) => c.run(), check: _count('tbody tr', 999)),
      _rows('create 10k rows', (c) => c.runLots(), check: _count('tbody tr', 10000)),
      _rows('append 1k rows to 10k', (c) => c.add(), setUp: (c) => c.runLots(), check: _count('tbody tr', 11000)),
      _rows('clear 1k rows', (c) => c.clear(), setUp: (c) => c.run(), check: _count('tbody tr', 0)),
      _rows('clear 10k rows', (c) => c.clear(), setUp: (c) => c.runLots(), check: _count('tbody tr', 0)),
      // Angular's tree benchmark.
      _tree('tree: create (${treeSize(_treeDepth)} nodes)', (c) => c.data = buildTree(_treeDepth, _treeValues1),
          check: _count('span', treeSize(_treeDepth))),
      _tree('tree: update values', (c) => c.data = buildTree(_treeDepth, _treeValues2),
          setUp: (c) => c.data = buildTree(_treeDepth, _treeValues1), check: _text('span', (t) => t == 'a')),
      _tree('tree: destroy', (c) => c.data = null,
          setUp: (c) => c.data = buildTree(_treeDepth, _treeValues1), check: _count('span', 0)),
      _tree('tree: detect changes (no change)', (c) {},
          setUp: (c) => c.data = buildTree(_treeDepth, _treeValues1), check: _count('span', treeSize(_treeDepth))),
      // Angular's largetable benchmark.
      _table('largetable: create ($_tableRows x $_tableCols)', (c) => c.data = buildTable(_tableRows, _tableCols, 'A'),
          check: _count('td', _tableRows * _tableCols)),
      _table('largetable: update', (c) => c.data = buildTable(_tableRows, _tableCols, 'B'),
          setUp: (c) => c.data = buildTable(_tableRows, _tableCols, 'A'), check: _text('td', (t) => t == 'B0/0')),
      _table('largetable: destroy', (c) => c.data = [],
          setUp: (c) => c.data = buildTable(_tableRows, _tableCols, 'A'), check: _count('td', 0)),
    ];

Future<JSArray<JSNumber>> _run(String name, int warmup, int iterations) async {
  final matches = _benchmarks().where((b) => b.name == name);
  if (matches.isEmpty) throw StateError('Unknown benchmark "$name"');
  final b = matches.first;
  final pairs = <double>[];
  for (var i = 0; i < warmup + iterations; i++) {
    await b.runOnce(i == 0, pairs);
  }
  final script = <JSNumber>[];
  final total = <JSNumber>[];
  for (var i = warmup; i < warmup + iterations; i++) {
    script.add(pairs[2 * i].toJS);
    total.add(pairs[2 * i + 1].toJS);
  }
  return [...script, ...total].toJS;
}

/// Publishes `window.threeWay` (see the top of this file).
void installBench(String framework) {
  threeWayApi = ThreeWayApi(
    info: (() => '$framework ${isDevMode() ? 'dev' : 'prod'} $_layoutSink'.toJS).toJS,
    names: (() => [for (final b in _benchmarks()) b.name.toJS].toJS).toJS,
    run: ((JSString name, JSNumber warmup, JSNumber iterations) =>
        _run(name.toDart, warmup.toDartInt, iterations.toDartInt).toJS).toJS,
  );
}
