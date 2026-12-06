// benchmark/runtime/suite.dart in Angular 22: the same benchmarks, setups,
// warm-up and timed runs. Each run creates a fresh application with
// `createApplication` (zoneless, the default of Angular 22 applications)
// and bootstraps the component on a new host element. The timed part is
// the state change, `markForCheck()` on the component and a synchronous
// `ApplicationRef.tick()`. Without zone.js a tick only refreshes views
// marked dirty; the template event listeners of the original apps mark
// their component dirty the same way before the scheduler ticks.
import {ChangeDetectorRef, Type, provideZonelessChangeDetection} from '@angular/core';
import {createApplication} from '@angular/platform-browser';

import {JsBenchmarkApp, LargeTableComponent, TreeRoot, buildTable, buildTree, treeSize} from './components';

export interface BenchResult {
  name: string;
  median: number;
  mean: number;
  min: number;
  samples: number[];
}

interface Bench<C> {
  name: string;
  type: Type<C>;
  tag: string;
  op: (c: C) => void;
  setUp?: (c: C, apply: (change: () => void) => void) => void;
  check?: (host: Element) => void;
}

function bench<C>(b: Bench<C>): Bench<unknown> {
  return b as unknown as Bench<unknown>;
}

async function runOnce(b: Bench<unknown>, verify: boolean): Promise<number> {
  const host = document.body.appendChild(document.createElement(b.tag));
  const app = await createApplication({providers: [provideZonelessChangeDetection()]});
  const ref = app.bootstrap(b.type, host);
  const component = ref.instance;
  const cdr = ref.injector.get(ChangeDetectorRef);
  b.setUp?.(component, (change) => {
    change();
    cdr.markForCheck();
    app.tick();
  });
  const start = performance.now();
  b.op(component);
  cdr.markForCheck();
  app.tick();
  const end = performance.now();
  if (verify) b.check?.(ref.location.nativeElement as Element);
  ref.destroy();
  app.destroy();
  host.remove();
  // Lets scheduled work of the destroyed app settle between runs.
  await new Promise((resolve) => setTimeout(resolve, 0));
  return end - start;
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

function benchmarks(): Bench<unknown>[] {
  return [
    bench<JsBenchmarkApp>({name: 'create 1k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.run(),
      check: count('tbody tr', 1000)}),
    bench<JsBenchmarkApp>({name: 'replace all 1k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.run(),
      setUp: (c, apply) => apply(() => c.run()), check: count('tbody tr', 1000)}),
    bench<JsBenchmarkApp>({name: 'partial update (every 10th of 1k)', type: JsBenchmarkApp, tag: 'js-bench',
      op: (c) => c.update(), setUp: (c, apply) => apply(() => c.run()), check: (host) => {
        const label = host.querySelector('tbody tr td:nth-child(2) a')!.textContent!;
        if (!label.endsWith(' !!!')) throw new Error(`Row 1 not updated: "${label}"`);
      }}),
    bench<JsBenchmarkApp>({name: 'select row', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.select(c.data[1].id),
      setUp: (c, apply) => apply(() => c.run()), check: count('tr.danger', 1)}),
    bench<JsBenchmarkApp>({name: 'swap rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.swapRows(),
      setUp: (c, apply) => apply(() => c.run()), check: count('tbody tr', 1000)}),
    bench<JsBenchmarkApp>({name: 'remove row', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.delete(c.data[3].id),
      setUp: (c, apply) => apply(() => c.run()), check: count('tbody tr', 999)}),
    bench<JsBenchmarkApp>({name: 'create 10k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.runLots(),
      check: count('tbody tr', 10000)}),
    bench<JsBenchmarkApp>({name: 'append 1k rows to 10k', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.add(),
      setUp: (c, apply) => apply(() => c.runLots()), check: count('tbody tr', 11000)}),
    bench<JsBenchmarkApp>({name: 'clear 1k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.clear(),
      setUp: (c, apply) => apply(() => c.run()), check: count('tbody tr', 0)}),
    bench<JsBenchmarkApp>({name: 'clear 10k rows', type: JsBenchmarkApp, tag: 'js-bench', op: (c) => c.clear(),
      setUp: (c, apply) => apply(() => c.runLots()), check: count('tbody tr', 0)}),
    bench<TreeRoot>({name: `tree: create (${treeSize(treeDepth)} nodes)`, type: TreeRoot, tag: 'tree-root',
      op: (c) => (c.data = buildTree(treeDepth, treeValues1)), check: count('span', treeSize(treeDepth))}),
    bench<TreeRoot>({name: 'tree: update values', type: TreeRoot, tag: 'tree-root',
      op: (c) => (c.data = buildTree(treeDepth, treeValues2)),
      setUp: (c, apply) => apply(() => (c.data = buildTree(treeDepth, treeValues1))), check: (host) => {
        const text = host.querySelector('span')!.textContent!.trim();
        if (text !== 'a') throw new Error(`Tree not updated: "${text}"`);
      }}),
    bench<TreeRoot>({name: 'tree: destroy', type: TreeRoot, tag: 'tree-root', op: (c) => (c.data = null),
      setUp: (c, apply) => apply(() => (c.data = buildTree(treeDepth, treeValues1))), check: count('span', 0)}),
    bench<TreeRoot>({name: 'tree: detect changes (no change)', type: TreeRoot, tag: 'tree-root', op: () => {},
      setUp: (c, apply) => apply(() => (c.data = buildTree(treeDepth, treeValues1))),
      check: count('span', treeSize(treeDepth))}),
    bench<LargeTableComponent>({name: `largetable: create (${tableRows} x ${tableCols})`, type: LargeTableComponent,
      tag: 'largetable', op: (c) => (c.data = buildTable(tableRows, tableCols, 'A')),
      check: count('td', tableRows * tableCols)}),
    bench<LargeTableComponent>({name: 'largetable: update', type: LargeTableComponent, tag: 'largetable',
      op: (c) => (c.data = buildTable(tableRows, tableCols, 'B')),
      setUp: (c, apply) => apply(() => (c.data = buildTable(tableRows, tableCols, 'A'))), check: (host) => {
        const text = host.querySelector('td')!.textContent!;
        if (text !== 'B0/0') throw new Error(`Table not updated: "${text}"`);
      }}),
    bench<LargeTableComponent>({name: 'largetable: destroy', type: LargeTableComponent, tag: 'largetable',
      op: (c) => (c.data = []),
      setUp: (c, apply) => apply(() => (c.data = buildTable(tableRows, tableCols, 'A'))), check: count('td', 0)}),
  ];
}

function result(name: string, samples: number[]): BenchResult {
  const sorted = [...samples].sort((a, b) => a - b);
  const mid = sorted.length >> 1;
  return {
    name,
    median: sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2,
    mean: samples.reduce((a, b) => a + b, 0) / samples.length,
    min: sorted[0],
    samples,
  };
}

/// Runs every benchmark `warmup` times untimed, then `iterations` times
/// timed, each run in a fresh application.
export async function runSuite(warmup: number, iterations: number, filter: string | null,
    log: (line: string) => void): Promise<BenchResult[]> {
  const results: BenchResult[] = [];
  for (const b of benchmarks()) {
    if (filter != null && !b.name.includes(filter)) continue;
    const samples: number[] = [];
    for (let i = 0; i < warmup + iterations; i++) {
      const ms = await runOnce(b, i === 0);
      if (i >= warmup) samples.push(ms);
    }
    const r = result(b.name, samples);
    results.push(r);
    log(`${r.name.padEnd(40)} median ${r.median.toFixed(2).padStart(8)} ms`);
  }
  return results;
}
