// Port of angular/packages/router/src/utils/view_transition.ts.
part of 'router_library.dart';

/// Creates a view transition for a navigation (the type of
/// [CREATE_VIEW_TRANSITION]): returns a future completing when the
/// transition started (the DOM snapshot was taken), or null to continue
/// right away.
typedef CreateViewTransition = Future<void>? Function(
    Injector injector, ActivatedRouteSnapshot from, ActivatedRouteSnapshot to, bool hasUAVisualTransition);

/// Provides the view transition helper when view transitions are enabled
/// (Angular's `CREATE_VIEW_TRANSITION`).
const InjectionToken<CreateViewTransition> CREATE_VIEW_TRANSITION =
    InjectionToken<CreateViewTransition>('view transition helper');

/// The options of `withViewTransitions` (Angular's
/// `VIEW_TRANSITION_OPTIONS`).
const InjectionToken<ViewTransitionOptions> VIEW_TRANSITION_OPTIONS =
    InjectionToken<ViewTransitionOptions>('view transition options');

/// Options to configure the View Transitions integration in the Router
/// (Angular's `ViewTransitionsFeatureOptions`).
class ViewTransitionsFeatureOptions {
  const ViewTransitionsFeatureOptions({this.skipInitialTransition = false, this.onViewTransitionCreated});

  /// Skips the very first call to `startViewTransition`. This can be useful
  /// for disabling the animation during the application's initial loading
  /// phase.
  final bool skipInitialTransition;

  /// A function to run after the `ViewTransition` is created, in an
  /// injection context.
  final void Function(ViewTransitionInfo transitionInfo)? onViewTransitionCreated;
}

/// The value of [VIEW_TRANSITION_OPTIONS]: the feature options plus the
/// mutable `skipNextTransition` flag.
class ViewTransitionOptions {
  ViewTransitionOptions({this.skipNextTransition = false, this.onViewTransitionCreated});

  bool skipNextTransition;
  final void Function(ViewTransitionInfo transitionInfo)? onViewTransitionCreated;
}

/// The information passed to `onViewTransitionCreated` (Angular's
/// `ViewTransitionInfo`).
class ViewTransitionInfo {
  const ViewTransitionInfo(this.transition, this.from, this.to);

  /// The `ViewTransition` returned by `document.startViewTransition` (a
  /// `web.ViewTransition` in the browser).
  final Object transition;

  /// The `ActivatedRouteSnapshot` that the navigation is transitioning from.
  final ActivatedRouteSnapshot from;

  /// The `ActivatedRouteSnapshot` that the navigation is transitioning to.
  final ActivatedRouteSnapshot to;
}

/// A helper function for using browser view transitions. This function
/// skips the call to `startViewTransition` if the browser does not support
/// it (Angular's `createViewTransition`).
///
/// Returns a future that resolves when the view transition callback begins.
Future<void>? createViewTransition(
    Injector injector, ActivatedRouteSnapshot from, ActivatedRouteSnapshot to, bool hasUAVisualTransition) {
  final transitionOptions = injector.get<ViewTransitionOptions>(VIEW_TRANSITION_OPTIONS);
  final document = injector.get<Object>(DOCUMENT);
  if (hasUAVisualTransition) {
    transitionOptions.skipNextTransition = false;
    return null;
  }

  final viewTransitionStarted = Completer<void>();
  Object? transition;
  if (!transitionOptions.skipNextTransition) {
    transition = startViewTransition(document, () {
      viewTransitionStarted.complete();
      return _createRenderPromise(injector);
    }, (error) {
      if (ngDevModeEnabled) {
        // ignore: avoid_print
        print(error);
      }
    });
  }
  if (transition == null) {
    // The browser does not support view transitions (or the transition is
    // skipped): `new Promise((resolve) => setTimeout(resolve))`.
    transitionOptions.skipNextTransition = false;
    return Future<void>(() {});
  }
  final onViewTransitionCreated = transitionOptions.onViewTransitionCreated;
  if (onViewTransitionCreated != null) {
    runInInjectionContext(injector, () => onViewTransitionCreated(ViewTransitionInfo(transition!, from, to)));
  }
  return viewTransitionStarted.future;
}

/// Creates a future that resolves after the next render.
Future<void> _createRenderPromise(Injector injector) {
  final completer = Completer<void>();
  afterNextRender(() => Timer.run(completer.complete), phase: AfterRenderPhase.read, injector: injector);
  return completer.future;
}
