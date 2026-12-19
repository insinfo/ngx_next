// Port of angular/packages/router/src/router_error_boundary.ts and
// router_error_boundary_feature.ts.
part of 'router_library.dart';

/// The contract between the [RouterOutlet] and the error boundaries (Angular's
/// `RouterErrorBoundaryHandler`).
///
/// The implementation is only provided when the application opts in with
/// [withErrorBoundaries]: everything except this contract is tree-shaken away
/// otherwise.
abstract interface class RouterErrorBoundaryHandler {
  /// Handles [error], thrown by the component of [activatedRoute] in [outlet].
  /// [details] is null when its creation failed.
  ///
  /// Throws the error when it is not handled.
  void handleError(Object error, ErrorDetails? details, RouterOutlet outlet, ActivatedRoute activatedRoute,
      EnvironmentInjector environmentInjector, ChildrenOutletContexts childContexts);
}

const InjectionToken<RouterErrorBoundaryHandler> ROUTER_ERROR_BOUNDARY_HANDLER =
    InjectionToken<RouterErrorBoundaryHandler>('Router Error Boundary Handler');

RedirectCommand? _unwrapRedirectCommand(Object? error) => switch (error) {
      RedirectCommand() => error,
      ErrorBoundaryWrappedError(:final cause) => _unwrapRedirectCommand(cause),
      BoundaryError(:final cause) => _unwrapRedirectCommand(cause),
      _ => null,
    };

/// The behavior of the router error boundaries (Angular's
/// `ErrorBoundaryHandler`), provided by [withErrorBoundaries].
class ErrorBoundaryHandler implements RouterErrorBoundaryHandler {
  ErrorBoundaryHandler(this._router, this._rootInjector, this._options);

  final Router _router;
  final EnvironmentInjector _rootInjector;
  final ErrorBoundaryOptions _options;

  @override
  void handleError(Object error, ErrorDetails? details, RouterOutlet outlet, ActivatedRoute activatedRoute,
          EnvironmentInjector environmentInjector, ChildrenOutletContexts childContexts) =>
      untracked(() {
        final redirect = _unwrapRedirectCommand(error);
        if (redirect != null) {
          unawaited(_router.navigateByUrl(
              redirect.redirectTo, redirect.navigationBehaviorOptions ?? const NavigationBehaviorOptions()));
        }

        final errorComponent = activatedRoute.snapshot.routeConfig?.errorComponent ?? _options.defaultErrorComponent;
        // ignore: only_throw_errors
        if (errorComponent == null && redirect == null) throw error;

        // The global handler is configured at the root of the application, so
        // it runs in the root injection context.
        final onError = _options.onError;
        if (onError != null) runInInjectionContext(_rootInjector, () => onError(error, details));

        // The navigation of a redirect replaces the current view: there is
        // nothing to render, and no reason to keep propagating the error.
        if (errorComponent == null) return;

        outlet.destroyActivatedComponent();
        outlet._isErrorComponentActive = true;
        // Errors thrown by the error component are not caught again, to avoid
        // infinite loops: they go to the next error boundary up the tree.
        final componentRef =
            outlet._activateComponent(errorComponent, activatedRoute, environmentInjector, childContexts, null);
        // The view was inserted where the failed one was, which the running
        // change detection (if any) is done with: it needs another pass. Angular
        // leaves it to the next tick.
        markViewForRefresh(componentRef.rootView!);
        if (!componentRef.def.inputs.containsKey('error')) return;
        try {
          componentRef.setInput('error', error);
        } on TypeError catch (e) {
          // The type of the input does not accept the error.
          if (ngDevModeEnabled) {
            consoleError("The 'error' input of the error component '${componentRef.def.type}' "
                'does not accept the caught error: $e\n$error');
          }
        }
      });
}
