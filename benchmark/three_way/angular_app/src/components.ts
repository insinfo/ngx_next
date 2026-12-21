// The benchmark components of benchmark/three_way, Angular 22 side. The Dart
// side (ngx_app/lib/components.dart) has the same markup, logic and data
// model, line by line:
//
// * JsBenchmarkApp: js-framework-benchmark's keyed Angular app
//   (frameworks/keyed/angular-cf), `@for ... track item.id`;
// * TreeComponent / TreeRoot: Angular's `tree` benchmark
//   (modules/benchmarks/src/tree), a recursive component with two `@if`s per
//   node;
// * LargeTableComponent: Angular's `largetable` benchmark (200 x 40), nested
//   `@for`s tracked by index.
//
// Every component is OnPush (the default of Angular 22 and of ngx_next,
// spelled out) with plain fields. The harness (bench.ts) changes the state,
// then calls `markForCheck()` on the component's own ChangeDetectorRef, as a
// template event listener does, and runs `ApplicationRef.tick()`.
import {ChangeDetectionStrategy, ChangeDetectorRef, Component, Input, inject} from '@angular/core';

// --- js-framework-benchmark -------------------------------------------------

export class RowData {
  constructor(
    readonly id: number,
    public label: string,
  ) {}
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

/// Park-Miller minimal standard generator: exact in doubles and in Dart
/// integers, so both sides build the same labels.
export class Lcg {
  private seed: number;

  constructor(seed: number) {
    this.seed = seed;
  }

  next(max: number): number {
    this.seed = (this.seed * 16807) % 2147483647;
    return this.seed % max;
  }
}

@Component({
  selector: 'js-bench',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
<div class="container">
  <div class="jumbotron"><div class="row"><div class="col-md-6"><h1>Keyed</h1></div></div></div>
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
  readonly cdr = inject(ChangeDetectorRef);
  data: RowData[] = [];
  selected: number | null = null;
  private nextId = 1;
  private readonly random = new Lcg(42);

  buildData(count: number): RowData[] {
    const data: RowData[] = [];
    for (let i = 0; i < count; i++) {
      data.push(new RowData(this.nextId++,
          `${adjectives[this.random.next(adjectives.length)]} ${colours[this.random.next(colours.length)]} ${nouns[this.random.next(nouns.length)]}`));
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

export class TreeNode {
  constructor(
    readonly value: string,
    readonly depth: number,
    readonly left: TreeNode | null,
    readonly right: TreeNode | null,
  ) {}
}

/// Angular's `buildTree`: a complete binary tree of `maxDepth` + 1 levels.
export function buildTree(maxDepth: number, values: string[], curDepth = 0): TreeNode {
  if (maxDepth === curDepth) return new TreeNode('', curDepth, null, null);
  return new TreeNode(values[curDepth % values.length], curDepth, buildTree(maxDepth, values, curDepth + 1),
      buildTree(maxDepth, values, curDepth + 1));
}

export function treeSize(maxDepth: number): number {
  return (1 << (maxDepth + 1)) - 1;
}

const emptyTree = new TreeNode('', 0, null, null);

@Component({
  selector: 'tree',
  changeDetection: ChangeDetectionStrategy.OnPush,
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
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [TreeComponent],
  template: `@if (data != null) {<tree [data]="data!"></tree>}`,
})
export class TreeRoot {
  readonly cdr = inject(ChangeDetectorRef);
  data: TreeNode | null = null;
}

// --- largetable -------------------------------------------------------------

export class TableCell {
  constructor(
    readonly row: number,
    readonly col: number,
    readonly value: string,
  ) {}
}

/// Angular's `buildTable`.
export function buildTable(rows: number, cols: number, prefix: string): TableCell[][] {
  const table: TableCell[][] = [];
  for (let r = 0; r < rows; r++) {
    const row: TableCell[] = [];
    for (let c = 0; c < cols; c++) row.push(new TableCell(r, c, `${prefix}${r}/${c}`));
    table.push(row);
  }
  return table;
}

@Component({
  selector: 'largetable',
  changeDetection: ChangeDetectionStrategy.OnPush,
  template:
    '<table><tbody>' +
    '@for (row of data; track $index) {<tr>' +
    `@for (cell of row; track $index) {<td [style.background-color]="cell.row % 2 === 0 ? '' : 'grey'">{{ cell.value }}</td>}` +
    '</tr>}' +
    '</tbody></table>',
})
export class LargeTableComponent {
  readonly cdr = inject(ChangeDetectorRef);
  data: TableCell[][] = [];
}
