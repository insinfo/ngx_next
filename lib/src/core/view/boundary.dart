// Runtime of `@boundary` blocks. Port of
// angular/packages/core/src/render3/instructions/boundary.ts (`LBoundary`,
// `ɵɵboundaryCreate`, `ɵɵgetBoundary`, `ɵɵboundaryUpdate`).
//
// A `@boundary` block compiles to a [BoundaryContainer]: branch 0 is the
// main content, branch i ≥ 1 the i-th `@error` block. The generated update
// pass computes the branch to show from the boundary state (Angular's
// `generateBoundaryConditions`):
//
//     c.error == null ? 0 : (<when 1> ? 1 : ... : <unconditional> or -1)
//
// and calls [BoundaryContainer.update]. The main view intercepts the errors
// thrown while it and its descendants are checked ([View.onError]); errors
// of its creation pass are caught by [BoundaryContainer.update] itself.
import '../di/injector.dart' show Injector;
import '../signals/primitives/graph.dart' show setActiveConsumer;
import 'view.dart';

/// The context of the view of an `@error` block: the `$error` and `$reset`
/// variables, captured when the view is created (Angular's
/// `{$error, $reset}` context object).
final class BoundaryErrorContext {
  BoundaryErrorContext(this.$error, this.$reset);

  /// The error the boundary caught.
  final Object $error;

  /// Retries rendering the boundary's main content.
  final void Function() $reset;
}

/// Base class of the generated views of `@error` blocks.
abstract class BoundaryErrorView<P extends View> extends EmbeddedView<P> {
  BoundaryErrorView(super.declaration, this.context);

  final BoundaryErrorContext context;
}

/// Hosts the view of a `@boundary` block: its main content, or the
/// `@error` block matching the error it caught (Angular's boundary
/// LContainers plus the `LBoundary` state object).
class BoundaryContainer extends ViewContainer {
  BoundaryContainer(super.hostView, super.anchor, this.factory, [this.branchAnchors]);
  // TODO(ngx): Angular records `performanceMarkFeature('NgBoundary')` here;
  // ngx has no feature usage marks (`performance.mark`) yet.

  /// Creates the view of [branch] (0: the main content, i ≥ 1: the i-th
  /// `@error` block, created with its [context]). Generated per block.
  final View Function(int branch, BoundaryErrorContext? context) factory;

  /// One anchor per branch, when the branches are rendered at different
  /// places (blocks inside an i18n message).
  final List<Object>? branchAnchors;

  @override
  Object get anchor {
    final anchors = branchAnchors;
    return anchors == null || _activeBranch < 0 ? super.anchor : anchors[_activeBranch];
  }

  /// The error the boundary caught, null while the main content renders
  /// (Angular's `LBoundary.error`).
  Object? error;

  /// The caught [error], read by the generated `when` conditions of the
  /// `@error` blocks (only evaluated once an error was caught).
  Object get caughtError => error!;

  /// Retries rendering the main content (`$reset`): clears the error and
  /// schedules a check of the host view (Angular's `LBoundary.reset`).
  void reset() {
    error = null;
    markViewForRefresh(hostView);
  }

  int _activeBranch = -1;

  /// The branch displayed (-1 before the first update).
  int get activeBranch => _activeBranch;

  /// Port of `ɵɵboundaryUpdate` (the main content is branch 0): switches to
  /// [branch], -1 when no `@error` block matches the caught error.
  void update(int branch) {
    if (branch == _activeBranch) return;
    if (ngDevModeEnabled && isInCheckNoChangesMode) {
      throw ExpressionChangedAfterItHasBeenCheckedError(_activeBranch, branch);
    }
    _activeBranch = branch;
    final prevConsumer = setActiveConsumer(null);
    try {
      if (views.isNotEmpty) remove(0);
      if (branch == -1) {
        throw BoundaryError('Unhandled error in @boundary fell through.', cause: error);
      }
      final View view;
      try {
        final context = branch == 0 ? null : BoundaryErrorContext(error!, reset);
        view = factory(branch, context);
        renderer.hydration?.prepareView(this, view);
        view.create();
        if (branch == 0) view.onError = (error, details) => _onPrimaryError(view, error, details);
      } catch (e, st) {
        // Errors of an `@error` block bubble to the enclosing boundaries.
        if (branch != 0) rethrow;
        _onPrimaryCreationError(e, st);
        // The view that failed to create is not inserted. The host view
        // finishes its pass and the next one renders the `@error` block.
        return;
      }
      insert(view, 0);
    } finally {
      setActiveConsumer(prevConsumer);
    }
  }

  /// Error thrown while the main view (or a descendant) is checked: the
  /// main view is removed and the host view re-checked, which renders the
  /// matching `@error` block.
  void _onPrimaryError(View primary, Object error, ErrorDetails details) {
    this.error = error;
    final handler = _errorHandler;
    if (handler != null) {
      handler.onViewError(error, details.withBoundary(BoundaryDetails(type: _boundaryType, reset: reset)));
    }
    final index = views.indexOf(primary);
    if (index >= 0) remove(index);
    markViewForRefresh(hostView);
  }

  /// Error thrown by the creation pass of the main view.
  void _onPrimaryCreationError(Object e, StackTrace st) {
    error = e;
    final handler = _errorHandler;
    if (handler != null) {
      final declarationInstance = hostView.declarationComponent;
      final type = declarationInstance?.runtimeType;
      handler.onViewError(
          encapsulateBoundaryError(e),
          ErrorDetails(
            declarationType: type,
            declarationInstance: declarationInstance,
            boundary: BoundaryDetails(type: type, reset: reset),
            stackTrace: st,
          ));
    }
    markViewForRefresh(hostView);
  }

  /// The application's [ErrorHandler] (Angular reads it from the host
  /// view's injector).
  ErrorHandler? get _errorHandler {
    final Injector injector = hostView.injector;
    return injector.get<ErrorHandler?>(ErrorHandler, optional: true);
  }

  /// The component whose template declares the boundary.
  Type? get _boundaryType => hostView.declarationComponent?.runtimeType;
}
