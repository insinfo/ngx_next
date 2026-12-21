// The benchmark harness of benchmark/three_way, Angular 22 side (the Dart
// side is ngx_app/lib/bench.dart, the same steps). It publishes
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
// Each run, in a fresh application (zoneless, `createApplication`):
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
import {ApplicationRef, ChangeDetectorRef, Type, isDevMode, provideZonelessChangeDetection} from '@angular/core';
import {createApplication} from '@angular/platform-browser';

import {JsBenchmarkApp, LargeTableComponent, TreeRoot, buildTable, buildTree, treeSize} from './components';

interface Bench<C extends {cdr: ChangeDetectorRef}> {
  name: string;
  type: Type<C>;
  tag: string;
  op: (c: C) => void;
  setUp?: (c: C) => void;
  check?: (host: Element) => void;
}

function bench<C extends {cdr: ChangeDetectorRef}>(b: Bench<C>): Bench<{cdr: ChangeDetectorRef}> {
  return b as unknown as Bench<{cdr: ChangeDetectorRef}>;
}

let layoutSink = 0;

function forceLayout(): void {
  layoutSink += document.body.offsetHeight;
}

function gc(): void {
  const f = (window as unknown as {gc?: () => void}).gc;
  if (f != null) f();
}

function apply<C extends {cdr: ChangeDetectorRef}>(app: ApplicationRef, c: C, change: (c: C) => void): void {
  change(c);
  c.cdr.markForCheck();
  app.tick();
}

async function runOnce(b: Bench<{cdr: ChangeDetectorRef}>, verify: boolean, out: number[]): Promise<void> {
  const host = document.body.appendChild(document.createElement(b.tag));
  const app = await createApplication({providers: [provideZonelessChangeDetection()]});
  const ref = app.bootstrap(b.type, host);
  const c = ref.instance;
  if (b.setUp != null) apply(app, c, b.setUp);
  forceLayout();
  gc();
  const start = performance.now();
  b.op(c);
  c.cdr.markForCheck();
  app.tick();
  const script = performance.now();
  forceLayout();
  const total = performance.now();
  if (verify && b.check != null) b.check(host);
  ref.destroy();
  app.destroy();
  host.remove();
  out.push(script - start, total - start);
  // Lets scheduled work of the destroyed app settle between runs.
  await new Promise((resolve) => setTimeout(resolve, 0));
}

const treeDepth = 10;
const tableRows = 200;
const tableCols = 40;
const treeValues1 = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K'];
const treeValues2 = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k'];

function count(selector: string, expected: number): (host: Element) => void {
  return (host) => {
    const n = host.querySelectorAll(selector).length;
    if (n !== expected) throw new Error(`Expected ${expected} "${selector}" elements after the timed run, found ${n}`);
  };
}

function text(selector: string, expected: (text: string) => boolean): (host: Element) => void {
  return (host) => {
    const t = (host.querySelector(selector)?.textContent ?? '').trim();
    if (!expected(t)) throw new Error(`Unexpected text of "${selector}" after the timed run: "${t}"`);
  };
}

function benchmarks(): Bench<{cdr: ChangeDetectorRef}>[] {
  return [
    // js-framework-benchmark (keyed).
    bench<JsBenchmarkApp>({name: 'create 1k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.run(),
      check: count('tbody tr', 1000)}),
    bench<JsBenchmarkApp>({name: 'replace all 1k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.run(),
      setUp: (c) => c.run(), check: text('tbody tr td', (t) => t === '1001')}),
    bench<JsBenchmarkApp>({name: 'partial update (every 10th of 1k)', type: JsBenchmarkApp, tag: 'js-bench',
      op: (c) => c.update(), setUp: (c) => c.run(), check: text('tbody tr td:nth-child(2) a', (t) => t.endsWith(' !!!'))}),
    bench<JsBenchmarkApp>({name: 'select row', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.select(c.data[1].id),
      setUp: (c) => c.run(), check: count('tr.danger', 1)}),
    bench<JsBenchmarkApp>({name: 'swap rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.swapRows(),
      setUp: (c) => c.run(), check: text('tbody tr:nth-child(2) td', (t) => t === '999')}),
    bench<JsBenchmarkApp>({name: 'remove row', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.delete(c.data[3].id),
      setUp: (c) => c.run(), check: count('tbody tr', 999)}),
    bench<JsBenchmarkApp>({name: 'create 10k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.runLots(),
      check: count('tbody tr', 10000)}),
    bench<JsBenchmarkApp>({name: 'append 1k rows to 10k', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.add(),
      setUp: (c) => c.runLots(), check: count('tbody tr', 11000)}),
    bench<JsBenchmarkApp>({name: 'clear 1k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.clear(),
      setUp: (c) => c.run(), check: count('tbody tr', 0)}),
    bench<JsBenchmarkApp>({name: 'clear 10k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.clear(),
      setUp: (c) => c.runLots(), check: count('tbody tr', 0)}),
    // Angular's tree benchmark.
    bench<TreeRoot>({name: `tree: create (${treeSize(treeDepth)} nodes)`, type: TreeRoot, tag: 'tree-root',
      op: (c) => (c.data = buildTree(treeDepth, treeValues1)), check: count('span', treeSize(treeDepth))}),
    bench<TreeRoot>({name: 'tree: update values', type: TreeRoot, tag: 'tree-root',
      op: (c) => (c.data = buildTree(treeDepth, treeValues2)),
      setUp: (c) => (c.data = buildTree(treeDepth, treeValues1)), check: text('span', (t) => t === 'a')}),
    bench<TreeRoot>({name: 'tree: destroy', type: TreeRoot, tag: 'tree-root', op: (c) => (c.data = null),
      setUp: (c) => (c.data = buildTree(treeDepth, treeValues1)), check: count('span', 0)}),
    bench<TreeRoot>({name: 'tree: detect changes (no change)', type: TreeRoot, tag: 'tree-root', op: () => {},
      setUp: (c) => (c.data = buildTree(treeDepth, treeValues1)), check: count('span', treeSize(treeDepth))}),
    // Angular's largetable benchmark.
    bench<LargeTableComponent>({name: `largetable: create (${tableRows} x ${tableCols})`, type: LargeTableComponent,
      tag: 'largetable', op: (c) => (c.data = buildTable(tableRows, tableCols, 'A')),
      check: count('td', tableRows * tableCols)}),
    bench<LargeTableComponent>({name: 'largetable: update', type: LargeTableComponent, tag: 'largetable',
      op: (c) => (c.data = buildTable(tableRows, tableCols, 'B')),
      setUp: (c) => (c.data = buildTable(tableRows, tableCols, 'A')), check: text('td', (t) => t === 'B0/0')}),
    bench<LargeTableComponent>({name: 'largetable: destroy', type: LargeTableComponent, tag: 'largetable',
      op: (c) => (c.data = []),
      setUp: (c) => (c.data = buildTable(tableRows, tableCols, 'A')), check: count('td', 0)}),
  ];
}

async function run(name: string, warmup: number, iterations: number): Promise<number[]> {
  const b = benchmarks().find((b) => b.name === name);
  if (b == null) throw new Error(`Unknown benchmark "${name}"`);
  const pairs: number[] = [];
  for (let i = 0; i < warmup + iterations; i++) {
    await runOnce(b, i === 0, pairs);
  }
  const script: number[] = [];
  const total: number[] = [];
  for (let i = warmup; i < warmup + iterations; i++) {
    script.push(pairs[2 * i]);
    total.push(pairs[2 * i + 1]);
  }
  return [...script, ...total];
}

/// Publishes `window.threeWay` (see the top of this file).
export function installBench(framework: string): void {
  (window as unknown as {threeWay: unknown}).threeWay = {
    info: () => `${framework} ${isDevMode() ? 'dev' : 'prod'} ${layoutSink}`,
    names: () => benchmarks().map((b) => b.name),
    run,
  };
}
