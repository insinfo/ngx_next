// The components of benchmark/runtime/components.dart in Angular 22
// (TypeScript), with the same markup, data and operations:
//
// * JsBenchmarkApp: js-framework-benchmark's keyed Angular app
//   (frameworks/keyed/angular-cf), `@for ... track item.id`;
// * TreeComponent: Angular's `tree` benchmark (modules/benchmarks/src/tree),
//   a recursive component with two `@if`s per node;
// * LargeTableComponent: Angular's `largetable` benchmark, nested `@for`s
//   tracked by index.
//
// Like the originals they use plain fields. Angular 22 made OnPush the
// default change detection strategy; the originals rely on the always-check
// strategy (mutated plain fields, then a tick), so the components set
// `ChangeDetectionStrategy.Eager` (the former `Default`).
import {ChangeDetectionStrategy, Component, Input} from '@angular/core';

// --- js-framework-benchmark -------------------------------------------------

export interface RowData {
  id: number;
  label: string;
}

const adjectives = [
  'pretty', 'large', 'big', 'small', 'tall', 'short', 'long', 'handsome', 'plain', 'quaint', 'clean',
  'elegant', 'easy', 'angry', 'crazy', 'helpful', 'mushy', 'odd', 'unsightly', 'adorable', 'important',
  'inexpensive', 'cheap', 'expensive', 'fancy',
];
const colours = ['red', 'yellow', 'blue', 'green', 'pink', 'brown', 'purple', 'brown', 'white', 'black', 'orange'];
const nouns = [
  'table', 'chair', 'house', 'bbq', 'desk', 'car', 'pony', 'cookie', 'sandwich', 'burger', 'pizza',
  'mouse', 'keyboard',
];

/// A seeded pseudo-random generator (mulberry32), so every run builds the
/// same labels (the Dart versions use `Random(42)`).
function seededRandom(seed: number): (max: number) => number {
  let a = seed >>> 0;
  return (max: number) => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * max);
  };
}

@Component({
  selector: 'js-bench',
  changeDetection: ChangeDetectionStrategy.Eager,
  template: `
<div class="container">
  <div class="jumbotron"><div class="row"><div class="col-md-6"><h1>Angular keyed</h1></div></div></div>
  <table class="table table-hover table-striped test-data">
    <tbody>
      @for (item of data; track item.id) {
        <tr [class.danger]="item.id === selected">
          <td class="col-md-1">{{ item.id }}</td>
          <td class="col-md-4"><a href="#" (click)="select(item.id)">{{ item.label }}</a></td>
          <td class="col-md-1"><a href="#" (click)="delete(item.id)"><span class="glyphicon glyphicon-remove" aria-hidden="true"></span></a></td>
          <td class="col-md-6"></td>
        </tr>
      }
    </tbody>
  </table>
  <span class="preloadicon glyphicon glyphicon-remove" aria-hidden="true"></span>
</div>
`,
})
export class JsBenchmarkApp {
  data: RowData[] = [];
  selected: number | null = null;
  private nextId = 1;
  private readonly random = seededRandom(42);

  buildData(count: number): RowData[] {
    const data: RowData[] = new Array(count);
    for (let i = 0; i < count; i++) {
      data[i] = {
        id: this.nextId++,
        label: `${adjectives[this.random(adjectives.length)]} ${colours[this.random(colours.length)]} ${nouns[this.random(nouns.length)]}`,
      };
    }
    return data;
  }

  run(): void {
    this.data = this.buildData(1000);
    this.selected = null;
  }

  runLots(): void {
    this.data = this.buildData(10000);
    this.selected = null;
  }

  add(): void {
    this.data = [...this.data, ...this.buildData(1000)];
  }

  update(): void {
    for (let i = 0; i < this.data.length; i += 10) {
      this.data[i].label += ' !!!';
    }
  }

  clear(): void {
    this.data = [];
    this.selected = null;
  }

  swapRows(): void {
    if (this.data.length > 998) {
      const a = this.data[1];
      this.data[1] = this.data[998];
      this.data[998] = a;
    }
  }

  select(id: number): void {
    this.selected = id;
  }

  delete(id: number): void {
    const i = this.data.findIndex((row) => row.id === id);
    if (i >= 0) this.data.splice(i, 1);
  }
}

// --- tree -------------------------------------------------------------------

export interface TreeNode {
  value: string;
  depth: number;
  left: TreeNode | null;
  right: TreeNode | null;
}

/// Angular's `buildTree`.
export function buildTree(maxDepth: number, values: string[], curDepth = 0): TreeNode {
  if (maxDepth === curDepth) return {value: '', depth: curDepth, left: null, right: null};
  return {
    value: values[curDepth % values.length],
    depth: curDepth,
    left: buildTree(maxDepth, values, curDepth + 1),
    right: buildTree(maxDepth, values, curDepth + 1),
  };
}

export function treeSize(maxDepth: number): number {
  return (1 << (maxDepth + 1)) - 1;
}

const emptyTree: TreeNode = {value: '', depth: 0, left: null, right: null};

@Component({
  selector: 'tree',
  changeDetection: ChangeDetectionStrategy.Eager,
  template:
    `<span [style.background-color]="data.depth % 2 === 0 ? '' : 'grey'"> {{ data.value }} </span>` +
    `@if (data.right != null) {<tree [data]="data.right!"></tree>}` +
    `@if (data.left != null) {<tree [data]="data.left!"></tree>}`,
})
export class TreeComponent {
  @Input() data: TreeNode = emptyTree;
}

@Component({
  selector: 'tree-root',
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [TreeComponent],
  template: `@if (data != null) {<tree [data]="data!"></tree>}`,
})
export class TreeRoot {
  data: TreeNode | null = null;
}

// --- largetable -------------------------------------------------------------

export interface TableCell {
  row: number;
  col: number;
  value: string;
}

/// Angular's `buildTable`.
export function buildTable(rows: number, cols: number, prefix: string): TableCell[][] {
  const table: TableCell[][] = [];
  for (let r = 0; r < rows; r++) {
    const row: TableCell[] = [];
    for (let c = 0; c < cols; c++) row.push({row: r, col: c, value: `${prefix}${r}/${c}`});
    table.push(row);
  }
  return table;
}

@Component({
  selector: 'largetable',
  changeDetection: ChangeDetectionStrategy.Eager,
  template:
    '<table><tbody>' +
    '@for (row of data; track $index) {<tr>' +
    `@for (cell of row; track $index) {<td [style.background-color]="cell.row % 2 === 0 ? '' : 'grey'">{{ cell.value }}</td>}` +
    '</tr>}' +
    '</tbody></table>',
})
export class LargeTableComponent {
  data: TableCell[][] = [];
}
