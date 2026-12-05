part of 'router_library.dart';

// Port of angular/packages/router/src/events.ts,
// navigation_canceling_error.ts and utils/navigations.ts.

/// What triggered a navigation (Angular's `NavigationTrigger`).
enum NavigationTrigger {
  /// A navigation started by the application (`navigateByUrl`, links...).
  imperative,

  /// A browser `popstate` event.
  popstate,

  /// A browser `hashchange` event.
  hashchange,
}

/// Identifies the type of a router event (Angular's `EventType`).
enum EventType {
  NavigationStart,
  NavigationEnd,
  NavigationCancel,
  NavigationError,
  RoutesRecognized,
  ResolveStart,
  ResolveEnd,
  GuardsCheckStart,
  GuardsCheckEnd,
  RouteConfigLoadStart,
  RouteConfigLoadEnd,
  ChildActivationStart,
  ChildActivationEnd,
  ActivationStart,
  ActivationEnd,
  Scroll,
  NavigationSkipped,
}

/// A router event (Angular's `Event` union). Sealed: switch over it
/// exhaustively.
sealed class Event {
  const Event();

  EventType get type;
}

/// Base for events of the router with an id and URL (Angular's
/// `RouterEvent`).
sealed class RouterEvent extends Event {
  const RouterEvent(this.id, this.url);

  /// A unique ID that the router assigns to every router navigation.
  final int id;

  /// The URL that is the destination for this navigation.
  final String url;
}

/// The state saved with a history entry by the router (`restoredState`).
typedef RestoredState = Map<String, Object?>;

/// An event triggered when a navigation starts.
final class NavigationStart extends RouterEvent {
  const NavigationStart(super.id, super.url,
      [this.navigationTrigger = NavigationTrigger.imperative, this.restoredState]);

  @override
  EventType get type => EventType.NavigationStart;

  /// What triggered the navigation.
  final NavigationTrigger navigationTrigger;

  /// The state of a popstate navigation (contains `navigationId`), else
  /// null.
  final RestoredState? restoredState;

  @override
  String toString() => "NavigationStart(id: $id, url: '$url')";
}

/// An event triggered when a navigation ends successfully.
final class NavigationEnd extends RouterEvent {
  const NavigationEnd(super.id, super.url, this.urlAfterRedirects);

  @override
  EventType get type => EventType.NavigationEnd;

  final String urlAfterRedirects;

  @override
  String toString() => "NavigationEnd(id: $id, url: '$url', urlAfterRedirects: '$urlAfterRedirects')";
}

/// Why a navigation was canceled (Angular's `NavigationCancellationCode`).
enum NavigationCancellationCode {
  /// A navigation failed because a guard returned a [UrlTree] to redirect.
  Redirect,

  /// A navigation failed because a more recent navigation started.
  SupersededByNewNavigation,

  /// A navigation failed because one of the resolvers completed without
  /// emitting a value.
  NoDataFromResolver,

  /// A navigation failed because a guard returned `false`.
  GuardRejected,

  /// A navigation was aborted by `Navigation.abort`.
  Aborted,
}

/// Why a navigation was skipped (Angular's `NavigationSkippedCode`).
enum NavigationSkippedCode {
  /// Same URL with `onSameUrlNavigation: 'ignore'`.
  IgnoredSameUrlNavigation,

  /// The `UrlHandlingStrategy` decided not to process the URL.
  IgnoredByUrlHandlingStrategy,
}

/// An event triggered when a navigation is canceled, directly or
/// indirectly (a guard returning false/UrlTree, a newer navigation...).
final class NavigationCancel extends RouterEvent {
  const NavigationCancel(super.id, super.url, this.reason, [this.code]);

  @override
  EventType get type => EventType.NavigationCancel;

  /// A description of why the navigation was cancelled (debug only).
  final String reason;

  final NavigationCancellationCode? code;

  @override
  String toString() => "NavigationCancel(id: $id, url: '$url')";
}

bool isRedirectingEvent(Object event) =>
    event is NavigationCancel &&
    (event.code == NavigationCancellationCode.Redirect ||
        event.code == NavigationCancellationCode.SupersededByNewNavigation);

/// An event triggered when a navigation is skipped.
final class NavigationSkipped extends RouterEvent {
  const NavigationSkipped(super.id, super.url, this.reason, [this.code]);

  @override
  EventType get type => EventType.NavigationSkipped;

  final String reason;
  final NavigationSkippedCode? code;

  @override
  String toString() => "NavigationSkipped(id: $id, url: '$url')";
}

/// An event triggered when a navigation fails due to an unexpected error.
final class NavigationError extends RouterEvent {
  const NavigationError(super.id, super.url, this.error, [this.target]);

  @override
  EventType get type => EventType.NavigationError;

  final Object? error;

  /// The target of the navigation when the error occurred (may be null if
  /// the error happened before recognition).
  final RouterStateSnapshot? target;

  @override
  String toString() => "NavigationError(id: $id, url: '$url', error: $error)";
}

/// An event triggered when routes are recognized.
final class RoutesRecognized extends RouterEvent {
  const RoutesRecognized(super.id, super.url, this.urlAfterRedirects, this.state);

  @override
  EventType get type => EventType.RoutesRecognized;

  final String urlAfterRedirects;
  final RouterStateSnapshot state;

  @override
  String toString() =>
      "RoutesRecognized(id: $id, url: '$url', urlAfterRedirects: '$urlAfterRedirects', state: $state)";
}

/// An event triggered at the start of the Guard phase of routing.
final class GuardsCheckStart extends RouterEvent {
  const GuardsCheckStart(super.id, super.url, this.urlAfterRedirects, this.state);

  @override
  EventType get type => EventType.GuardsCheckStart;

  final String urlAfterRedirects;
  final RouterStateSnapshot state;

  @override
  String toString() =>
      "GuardsCheckStart(id: $id, url: '$url', urlAfterRedirects: '$urlAfterRedirects', state: $state)";
}

/// An event triggered at the end of the Guard phase of routing.
final class GuardsCheckEnd extends RouterEvent {
  const GuardsCheckEnd(super.id, super.url, this.urlAfterRedirects, this.state, this.shouldActivate);

  @override
  EventType get type => EventType.GuardsCheckEnd;

  final String urlAfterRedirects;
  final RouterStateSnapshot state;
  final bool shouldActivate;

  @override
  String toString() => "GuardsCheckEnd(id: $id, url: '$url', urlAfterRedirects: '$urlAfterRedirects', "
      'state: $state, shouldActivate: $shouldActivate)';
}

/// An event triggered at the start of the Resolve phase of routing.
final class ResolveStart extends RouterEvent {
  const ResolveStart(super.id, super.url, this.urlAfterRedirects, this.state);

  @override
  EventType get type => EventType.ResolveStart;

  final String urlAfterRedirects;
  final RouterStateSnapshot state;

  @override
  String toString() => "ResolveStart(id: $id, url: '$url', urlAfterRedirects: '$urlAfterRedirects', state: $state)";
}

/// An event triggered at the end of the Resolve phase of routing.
final class ResolveEnd extends RouterEvent {
  const ResolveEnd(super.id, super.url, this.urlAfterRedirects, this.state);

  @override
  EventType get type => EventType.ResolveEnd;

  final String urlAfterRedirects;
  final RouterStateSnapshot state;

  @override
  String toString() => "ResolveEnd(id: $id, url: '$url', urlAfterRedirects: '$urlAfterRedirects', state: $state)";
}

/// An event triggered before lazy loading a route configuration.
final class RouteConfigLoadStart extends Event {
  const RouteConfigLoadStart(this.route);

  @override
  EventType get type => EventType.RouteConfigLoadStart;

  final Route route;

  @override
  String toString() => 'RouteConfigLoadStart(path: ${route.path})';
}

/// An event triggered when a route has been lazy loaded.
final class RouteConfigLoadEnd extends Event {
  const RouteConfigLoadEnd(this.route);

  @override
  EventType get type => EventType.RouteConfigLoadEnd;

  final Route route;

  @override
  String toString() => 'RouteConfigLoadEnd(path: ${route.path})';
}

String _snapshotPath(ActivatedRouteSnapshot snapshot) {
  final path = snapshot.routeConfig?.path;
  return path == null || path.isEmpty ? '' : path;
}

/// An event triggered at the start of the child-activation part of the
/// Resolve phase of routing.
final class ChildActivationStart extends Event {
  const ChildActivationStart(this.snapshot);

  @override
  EventType get type => EventType.ChildActivationStart;

  final ActivatedRouteSnapshot snapshot;

  @override
  String toString() => "ChildActivationStart(path: '${_snapshotPath(snapshot)}')";
}

/// An event triggered at the end of the child-activation part of the
/// Resolve phase of routing.
final class ChildActivationEnd extends Event {
  const ChildActivationEnd(this.snapshot);

  @override
  EventType get type => EventType.ChildActivationEnd;

  final ActivatedRouteSnapshot snapshot;

  @override
  String toString() => "ChildActivationEnd(path: '${_snapshotPath(snapshot)}')";
}

/// An event triggered at the start of the activation part of the Resolve
/// phase of routing.
final class ActivationStart extends Event {
  const ActivationStart(this.snapshot);

  @override
  EventType get type => EventType.ActivationStart;

  final ActivatedRouteSnapshot snapshot;

  @override
  String toString() => "ActivationStart(path: '${_snapshotPath(snapshot)}')";
}

/// An event triggered at the end of the activation part of the Resolve
/// phase of routing.
final class ActivationEnd extends Event {
  const ActivationEnd(this.snapshot);

  @override
  EventType get type => EventType.ActivationEnd;

  final ActivatedRouteSnapshot snapshot;

  @override
  String toString() => "ActivationEnd(path: '${_snapshotPath(snapshot)}')";
}

/// An event triggered by scrolling (Angular's `Scroll`).
final class Scroll extends Event {
  const Scroll(this.routerEvent, this.position, this.anchor, [this.scrollBehavior]);

  @override
  EventType get type => EventType.Scroll;

  /// The [NavigationEnd] or [NavigationSkipped] that triggered the scroll.
  final RouterEvent routerEvent;

  /// The `[x, y]` position to restore (popstate navigations), or null.
  final List<num>? position;

  /// The anchor (fragment) to scroll to, or null.
  final String? anchor;

  final NavigationResetBehavior? scrollBehavior;

  @override
  String toString() {
    final p = position;
    final pos = p != null ? '${jsString(p[0])}, ${jsString(p[1])}' : null;
    return "Scroll(anchor: '$anchor', position: '$pos')";
  }
}

/// Internal: emitted right before routes are activated.
class BeforeActivateRoutes {
  const BeforeActivateRoutes();
}

/// Internal: emitted right before routes are recognized.
class BeforeRoutesRecognized {
  const BeforeRoutesRecognized();
}

/// Internal: asks the router to redirect.
class RedirectRequest {
  const RedirectRequest(this.url, this.navigationBehaviorOptions);
  final UrlTree url;
  final NavigationBehaviorOptions? navigationBehaviorOptions;
}

bool isPublicRouterEvent(Object e) => e is Event;

/// Returns a string representation of a router event (Angular's
/// `stringifyEvent`).
String stringifyEvent(Event routerEvent) => routerEvent.toString();

// ----- navigation_canceling_error.ts -----

/// An error that cancels the current navigation (Angular's
/// `NavigationCancelingError`); with [url] set it is a redirect.
class NavigationCancelingError implements Exception {
  NavigationCancelingError(this.message, this.cancellationCode, {this.url, this.navigationBehaviorOptions});

  final String message;
  final NavigationCancellationCode cancellationCode;

  /// The redirect target, for redirecting errors.
  final UrlTree? url;
  final NavigationBehaviorOptions? navigationBehaviorOptions;

  @override
  String toString() => 'NavigationCancelingError: $message';
}

NavigationCancelingError redirectingNavigationError(UrlSerializer urlSerializer, Object redirect) {
  final UrlTree redirectTo;
  final NavigationBehaviorOptions? options;
  if (redirect is UrlTree) {
    redirectTo = redirect;
    options = null;
  } else {
    final cmd = redirect as RedirectCommand;
    redirectTo = cmd.redirectTo;
    options = cmd.navigationBehaviorOptions;
  }
  return NavigationCancelingError(
      'Redirecting to "${urlSerializer.serialize(redirectTo)}"', NavigationCancellationCode.Redirect,
      url: redirectTo, navigationBehaviorOptions: options);
}

NavigationCancelingError navigationCancelingError(String? message, NavigationCancellationCode code) =>
    NavigationCancelingError(message ?? '', code);

bool isRedirectingNavigationCancelingError(Object? error) => error is NavigationCancelingError && error.url != null;

bool isNavigationCancelingError(Object? error) => error is NavigationCancelingError;

// ----- utils/navigations.ts -----

/// Runs [action] once the next navigation completes, fails or is skipped
/// (redirects and superseded navigations are waited through).
void afterNextNavigation(Router router, void Function() action) {
  late StreamSubscription<Event> sub;
  sub = router.events.listen((e) {
    final bool done;
    if (e is NavigationEnd || e is NavigationSkipped) {
      done = true;
    } else if (e is NavigationCancel) {
      done = !(e.code == NavigationCancellationCode.Redirect ||
          e.code == NavigationCancellationCode.SupersededByNewNavigation);
    } else {
      done = e is NavigationError;
    }
    if (!done) return;
    sub.cancel();
    action();
  });
}
