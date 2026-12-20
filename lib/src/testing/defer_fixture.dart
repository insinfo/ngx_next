// Port of angular/packages/core/testing/src/defer.ts (DeferBlockFixture)
// and core/src/defer/discovery.ts (getDeferBlocks).
import '../core/defer/defer.dart';
import '../core/view/view.dart';
import 'component_fixture.dart';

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
/// components it hosts, without entering `@defer` blocks, in template order
/// (Angular's `getDeferBlocks`).
void collectDeferBlocks(View view, List<DeferBlock> out) {
  for (final child in view.debugChildren) {
    switch (child) {
      case DeferBlock():
        out.add(child);
      case ViewContainer():
        for (final embedded in child.views) {
          collectDeferBlocks(embedded, out);
        }
      case ComponentRef<Object?>():
        collectDeferBlocks(child.componentView, out);
    }
  }
}
