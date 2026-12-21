// The benchmark components of benchmark/three_way, ngx_next side, compiled by
// `ngx build`. The Angular side (angular_app/src/components.ts) has the same
// markup, logic and data model, line by line:
//
// * [JsBenchmarkApp]: js-framework-benchmark's keyed Angular app
//   (frameworks/keyed/angular-cf), `@for ... track item.id`;
// * [TreeComponent] / [TreeRoot]: Angular's `tree` benchmark
//   (modules/benchmarks/src/tree), a recursive component with two `@if`s per
//   node;
// * [LargeTableComponent]: Angular's `largetable` benchmark (200 x 40),
//   nested `@for`s tracked by index.
//
// Every component is OnPush (the default of ngx_next and of Angular 22,
// spelled out) with plain fields. The harness (bench.dart) changes the state,
// then calls `markForCheck()` on the component's own ChangeDetectorRef, as a
// template event listener does, and runs `ApplicationRef.tick()`.
import 'package:ngx_next/core.dart';

// --- js-framework-benchmark -------------------------------------------------

class RowData {
  RowData(this.id, this.label);
  final int id;
  String label;
}

const _adjectives = [
  'pretty', 'large', 'big', 'small', 'tall', 'short', 'long', 'handsome', 'plain', 'quaint', 'clean', //
  'elegant', 'easy', 'angry', 'crazy', 'helpful', 'mushy', 'odd', 'unsightly', 'adorable', 'important',
  'inexpensive', 'cheap', 'expensive', 'fancy',
];
const _colours = ['red', 'yellow', 'blue', 'green', 'pink', 'brown', 'purple', 'brown', 'white', 'black', 'orange'];
const _nouns = [
  'table', 'chair', 'house', 'bbq', 'desk', 'car', 'pony', 'cookie', 'sandwich', 'burger', 'pizza', //
  'mouse', 'keyboard',
];

/// Park-Miller minimal standard generator: exact in doubles and in Dart
/// integers, so both sides build the same labels.
class Lcg {
  Lcg(this._seed);
  int _seed;

  int next(int max) {
    _seed = (_seed * 16807) % 2147483647;
    return _seed % max;
  }
}

@Component(
  selector: 'js-bench',
  changeDetection: ChangeDetectionStrategy.onPush,
  template: '''
<div class="container">
  <div class="jumbotron"><div class="row"><div class="col-md-6"><h1>Keyed</h1></div></div></div>
  <table class="table table-hover table-striped test-data">
    <tbody>
      @for (item of data; track item.id) {
        <tr [class.danger]="item.id == selected">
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
''',
)
class JsBenchmarkApp {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  List<RowData> data = [];
  int? selected;
  int _nextId = 1;
  final Lcg _random = Lcg(42);

  List<RowData> buildData(int count) {
    final data = <RowData>[];
    for (var i = 0; i < count; i++) {
      data.add(RowData(_nextId++,
          '${_adjectives[_random.next(_adjectives.length)]} ${_colours[_random.next(_colours.length)]} ${_nouns[_random.next(_nouns.length)]}'));
    }
    return data;
  }

  void run() {
    data = buildData(1000);
    selected = null;
  }

  void runLots() {
    data = buildData(10000);
    selected = null;
  }

  void add() {
    data = [...data, ...buildData(1000)];
  }

  void update() {
    for (var i = 0; i < data.length; i += 10) {
      data[i].label += ' !!!';
    }
  }

  void clear() {
    data = [];
    selected = null;
  }

  void swapRows() {
    if (data.length > 998) {
      final a = data[1];
      data[1] = data[998];
      data[998] = a;
    }
  }

  void select(int id) {
    selected = id;
  }

  void delete(int id) {
    final i = data.indexWhere((row) => row.id == id);
    if (i >= 0) data.removeAt(i);
  }
}

// --- tree -------------------------------------------------------------------

class TreeNode {
  TreeNode(this.value, this.depth, this.left, this.right);
  final String value;
  final int depth;
  final TreeNode? left;
  final TreeNode? right;
}

/// Angular's `buildTree`: a complete binary tree of [maxDepth] + 1 levels.
TreeNode buildTree(int maxDepth, List<String> values, [int curDepth = 0]) {
  if (maxDepth == curDepth) return TreeNode('', curDepth, null, null);
  return TreeNode(values[curDepth % values.length], curDepth, buildTree(maxDepth, values, curDepth + 1),
      buildTree(maxDepth, values, curDepth + 1));
}

int treeSize(int maxDepth) => (1 << (maxDepth + 1)) - 1;

final TreeNode _emptyTree = TreeNode('', 0, null, null);

@Component(
  selector: 'tree',
  changeDetection: ChangeDetectionStrategy.onPush,
  template: '<span [style.background-color]="data.depth % 2 == 0 ? \'\' : \'grey\'"> {{ data.value }} </span>'
      '@if (data.right != null) {<tree [data]="data.right!"></tree>}'
      '@if (data.left != null) {<tree [data]="data.left!"></tree>}',
)
class TreeComponent {
  @Input()
  TreeNode data = _emptyTree;
}

@Component(
  selector: 'tree-root',
  changeDetection: ChangeDetectionStrategy.onPush,
  imports: [TreeComponent],
  template: '@if (data != null) {<tree [data]="data!"></tree>}',
)
class TreeRoot {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  TreeNode? data;
}

// --- largetable -------------------------------------------------------------

class TableCell {
  TableCell(this.row, this.col, this.value);
  final int row;
  final int col;
  final String value;
}

/// Angular's `buildTable`.
List<List<TableCell>> buildTable(int rows, int cols, String prefix) {
  final table = <List<TableCell>>[];
  for (var r = 0; r < rows; r++) {
    final row = <TableCell>[];
    for (var c = 0; c < cols; c++) {
      row.add(TableCell(r, c, '$prefix$r/$c'));
    }
    table.add(row);
  }
  return table;
}

@Component(
  selector: 'largetable',
  changeDetection: ChangeDetectionStrategy.onPush,
  template: '<table><tbody>'
      '@for (row of data; track \$index) {<tr>'
      '@for (cell of row; track \$index) {<td [style.background-color]="cell.row % 2 == 0 ? \'\' : \'grey\'">{{ cell.value }}</td>}'
      '</tr>}'
      '</tbody></table>',
)
class LargeTableComponent {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  List<List<TableCell>> data = [];
}
