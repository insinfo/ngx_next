// Port of angular/packages/core/testing/src/defer.ts (DeferBlockFixture)
// and core/src/defer/discovery.ts (getDeferBlocks).
import '../core/defer/defer.dart';
import '../core/view/view.dart';
import 'component_fixture.dart';
import 'debug_element.dart' show activeTestRenderer;

/// A `@defer` block of a fixture, whose states tests render explicitly
/// (Angular's `DeferBlockFixture`). Usually used with
/// `deferBlockBehavior: DeferBlockBehavior.manual`.
class DeferBlockFixture {
  DeferBlockFixture(this._block, this._componentFixture);

  final DeferBlock _block;
  final ComponentFixture<Object?> _componentFixture;

  /// The state the block currently renders (null before the first one).
  DeferBlockState? get state => _block.state;

  /// Renders [state]: the `@placeholder`, `@loading` or `@error` block, or
  /// the main content once the dependencies are loaded. `minimum` / `after`
  /// timing is skipped. Throws if the block has no sub-block for [state].
  Future<void> render(DeferBlockState state) async {
    if (!_block.hasStateTemplate(state)) {
      final name = _stateName(state);
      throw StateError('Tried to render this defer block in the `$name` state, '
          'but there was no @${name.toLowerCase()} block defined in a template.');
    }
    if (state == DeferBlockState.complete) await _block.triggerResourceLoading();
    _block.renderState(state);
    _componentFixture.detectChanges();
  }

  /// The `@defer` blocks inside the content this block renders.
  Future<List<DeferBlockFixture>> getDeferBlocks() {
    final blocks = <DeferBlock>[];
    if (_block.views.isNotEmpty) collectDeferBlocks(_block.views.first, blocks);
    return Future.value([for (final b in blocks) DeferBlockFixture(b, _componentFixture)]);
  }
}

String _stateName(DeferBlockState state) => switch (state) {
      DeferBlockState.placeholder => 'Placeholder',
      DeferBlockState.loading => 'Loading',
      DeferBlockState.error => 'Error',
      DeferBlockState.complete => 'Main',
    };

/// Collects the `@defer` blocks of [view], of its embedded views and of the
/// components it hosts, without entering `@defer` blocks, in document order
/// (Angular's `getDeferBlocks`, which follows template order).
void collectDeferBlocks(View view, List<DeferBlock> out) {
  final found = <DeferBlock>[];
  _collect(view, found);
  if (found.length > 1) _sortInDocumentOrder(found);
  out.addAll(found);
}

void _collect(View view, List<DeferBlock> out) {
  for (final container in view.debugContainers) {
    if (container is DeferBlock) {
      out.add(container);
      continue;
    }
    for (final child in container.views) {
      _collect(child, out);
    }
  }
  for (final component in view.debugComponents) {
    _collect(component.componentView, out);
  }
}

/// Containers and child components are kept in separate lists by views;
/// the anchors' positions in the document give the template order.
void _sortInDocumentOrder(List<DeferBlock> blocks) {
  final renderer = activeTestRenderer;
  List<int> path(Object node) {
    final indices = <int>[];
    Object? current = node;
    while (current != null) {
      final parent = renderer.parentOf(current);
      if (parent == null) break;
      final siblings = renderer.childNodesOf(parent);
      var index = -1;
      for (var i = 0; i < siblings.length; i++) {
        if (siblings[i] == current) {
          index = i;
          break;
        }
      }
      indices.add(index);
      current = parent;
    }
    return indices.reversed.toList();
  }

  final paths = {for (final b in blocks) b: path(b.anchor)};
  int compare(DeferBlock a, DeferBlock b) {
    final pa = paths[a]!;
    final pb = paths[b]!;
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
    }
    return pa.length.compareTo(pb.length);
  }

  // A stable sort keeps the discovery order of blocks at the same position.
  final indexed = [for (var i = 0; i < blocks.length; i++) (i, blocks[i])];
  indexed.sort((x, y) {
    final c = compare(x.$2, y.$2);
    return c != 0 ? c : x.$1.compareTo(y.$1);
  });
  for (var i = 0; i < blocks.length; i++) {
    blocks[i] = indexed[i].$2;
  }
}
