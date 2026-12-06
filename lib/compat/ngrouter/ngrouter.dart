/// AngularDart compatibility: `package:ngrouter/ngrouter.dart` (ngrouter
/// 4.0.0-dev.3) on ngx_next.
///
/// Maps application URLs into application states, to support deep-linking and
/// navigation.
///
/// Replace `import 'package:ngrouter/ngrouter.dart'` with
/// `import 'package:ngx_next/compat/ngrouter/ngrouter.dart'`. Differences
/// from ngrouter (see the sources in `lib/src/compat/router`):
///
/// * `RouteDefinition(component: ...)` takes the `ComponentFactory` of the
///   compatibility layer (the `FooComponentNgFactory` of the compiled
///   component).
/// * The provider lists ([routerProviders], [routerProvidersHash]) are
///   ngx_next providers ([routerModule] and [routerHashModule] hold them).
/// * `LocationStrategy.onPopState` / `PlatformLocation.onPopState` listeners
///   receive a platform-neutral [LocationChangeEvent] instead of a DOM
///   `Event`; [BrowserPlatformLocation] delegates to the ngx_next
///   `PlatformLocation`, so the router also runs during server-side
///   rendering.
/// * [RouterLink.onClick] takes the ngx_next `DomEvent`;
///   [RouterLinkActive.links] is a `QueryList`.
/// * Navigations are pending tasks of the application (`whenStable`,
///   server-side rendering) and the activated components are marked for
///   check, so the router works with `NgZone` and zoneless change detection.
library;

export '../../src/compat/router/constants.dart' show routerDirectives, routerHashModule, routerModule, routerProviders, routerProvidersHash;
export '../../src/compat/router/directives/router_link_active_directive.dart' show RouterLinkActive;
export '../../src/compat/router/directives/router_link_directive.dart' show RouterLink;
export '../../src/compat/router/directives/router_outlet_directive.dart' show RouterOutlet;
export '../../src/compat/router/lifecycle.dart';
export '../../src/compat/router/location.dart';
export '../../src/compat/router/route_definition.dart' show RouteDefinition;
export '../../src/compat/router/route_path.dart' show RoutePath;
export '../../src/compat/router/router/navigation_params.dart' show NavigationParams;
export '../../src/compat/router/router/router.dart' show Router, NavigationResult;
export '../../src/compat/router/router/router_state.dart' show RouterState;
export '../../src/compat/router/router_hook.dart' show RouterHook;
