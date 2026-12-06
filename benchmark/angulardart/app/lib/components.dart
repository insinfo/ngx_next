// The components of benchmark/runtime/components.dart ported to classic
// AngularDart, with the same markup, data and operations:
//
// * [JsBenchmarkApp]: js-framework-benchmark's keyed Angular app, with
//   `*ngFor` and `trackBy` (the `@for ... track item.id` of the original);
// * [TreeComponent]: Angular's `tree` benchmark, a recursive component with
//   two `*ngIf`s per node;
// * [LargeTableComponent]: Angular's `largetable` benchmark, nested
//   `*ngFor`s with a track-by-index function.
//
// Written for ngdart; benchmark/angulardart/runtime_bench.dart rewrites the
// `package:ngdart/` imports for ngx_dart. Like the originals they use plain
// fields and the default change detection strategy.
import 'dart:math' as math;

import 'package:ngdart/angular.dart';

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

@Component(
  selector: 'js-bench',
  template: '''
<div class="container">
  <div class="jumbotron"><div class="row"><div class="col-md-6"><h1>AngularDart keyed</h1></div></div></div>
  <table class="table table-hover table-striped test-data">
    <tbody>
      <tr *ngFor="let item of data; trackBy: itemById" [class.danger]="item.id == selected">
        <td class="col-md-1">{{ item.id }}</td>
        <td class="col-md-4"><a href="#" (click)="select(item.id)">{{ item.label }}</a></td>
        <td class="col-md-1"><a href="#" (click)="delete(item.id)"><span class="glyphicon glyphicon-remove" aria-hidden="true"></span></a></td>
        <td class="col-md-6"></td>
      </tr>
    </tbody>
  </table>
  <span class="preloadicon glyphicon glyphicon-remove" aria-hidden="true"></span>
</div>
''',
  directives: [NgFor],
)
class JsBenchmarkApp {
  List<RowData> data = [];
  int? selected;
  int _nextId = 1;
  final math.Random _random = math.Random(42);

  Object? itemById(int index, dynamic item) => (item as RowData).id;

  List<RowData> buildData(int count) {
    return [
      for (var i = 0; i < count; i++)
        RowData(
          _nextId++,
          '${_adjectives[_random.nextInt(_adjectives.length)]} '
          '${_colours[_random.nextInt(_colours.length)]} '
          '${_nouns[_random.nextInt(_nouns.length)]}',
        ),
    ];
  }

  void run() {
    data = buildData(1000);
    selected = null;
  }

  void runLots() {
    data = buildData(10000);
    selected = null;
  }

  void add() => data = [...data, ...buildData(1000)];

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

  void select(int id) => selected = id;

  void delete(int id) => data.removeWhere((row) => row.id == id);
}

// --- tree -------------------------------------------------------------------

class TreeNode {
  TreeNode(this.value, this.depth, this.left, this.right);
  final String value;
  final int depth;
  final TreeNode? left;
  final TreeNode? right;
}

/// Angular's `buildTree`: a complete binary tree of [maxDepth] + 1 levels
/// whose node values come from [values] in breadth-first order.
TreeNode buildTree(int maxDepth, List<String> values, [int curDepth = 0]) {
  if (maxDepth == curDepth) return TreeNode('', curDepth, null, null);
  return TreeNode(values[curDepth % values.length], curDepth, buildTree(maxDepth, values, curDepth + 1),
      buildTree(maxDepth, values, curDepth + 1));
}

/// Counts the nodes of a tree built by [buildTree].
int treeSize(int maxDepth) => (1 << (maxDepth + 1)) - 1;

@Component(
  selector: 'tree',
  template: '<span [style.background-color]="data.depth % 2 == 0 ? \'\' : \'grey\'"> {{ data.value }} </span>'
      '<tree *ngIf="data.right != null" [data]="data.right!"></tree>'
      '<tree *ngIf="data.left != null" [data]="data.left!"></tree>',
  directives: [NgIf, TreeComponent],
)
class TreeComponent {
  @Input()
  TreeNode data = emptyTree;
}

final TreeNode emptyTree = TreeNode('', 0, null, null);

@Component(
  selector: 'tree-root',
  template: '<tree *ngIf="data != null" [data]="data!"></tree>',
  directives: [NgIf, TreeComponent],
)
class TreeRoot {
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
List<List<TableCell>> buildTable(int rows, int cols, String prefix) => [
      for (var r = 0; r < rows; r++) [for (var c = 0; c < cols; c++) TableCell(r, c, '$prefix$r/$c')],
    ];

@Component(
  selector: 'largetable',
  template: '<table><tbody>'
      '<tr *ngFor="let row of data; trackBy: trackByIndex">'
      '<td *ngFor="let cell of row; trackBy: trackByIndex" '
      '[style.background-color]="cell.row % 2 == 0 ? \'\' : \'grey\'">{{ cell.value }}</td>'
      '</tr>'
      '</tbody></table>',
  directives: [NgFor],
)
class LargeTableComponent {
  List<List<TableCell>> data = const [];

  Object? trackByIndex(int index, dynamic item) => index;
}
