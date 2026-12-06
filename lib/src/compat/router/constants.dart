// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/src/constants.dart` (AngularDart router).
//
// ngx_next: the provider lists are ngx_next providers (each `ClassProvider`
// has the factory creating the class), usable in `Injector.create`,
// component `providers` and `bootstrapApplication`. They provide the same
// tokens as ngrouter's.

import '../../core/di/injector.dart';
import 'directives/router_link_active_directive.dart';
import 'directives/router_link_directive.dart';
import 'directives/router_outlet_directive.dart';
import 'location.dart';
import 'router/router.dart';
import 'router/router_impl.dart';
import 'router_hook.dart';

/// The main [Router] directives.
///
/// Attach to a @[Component]'s directives when using any other the Router
/// directives.
/// ```
/// @Component(
///   selector: 'my-app',
///   directives: [routerDirectives]
///   template: '<router-outlet></router-outlet>'
/// )
/// class MyApp {}
/// ```
const List<Type> routerDirectives = [RouterOutlet, RouterLink, RouterLinkActive];

/// The main [Router] providers.
///
/// The [routerProviders] should be added to the app's root injector.
/// ```
/// @GenerateInjector([routerProviders])
/// final InjectorFactory appInjector = ng.appInjector$Injector;
/// ...
/// runApp(ng.MyAppComponentNgFactory, createInjector: appInjector);
/// ```
const List<Provider> routerProviders = [
  ClassProvider(LocationStrategy, createPathLocationStrategy),
  ClassProvider(PlatformLocation, createBrowserPlatformLocation),
  ClassProvider(Location, createLocation),
  ClassProvider(Router, createRouterImpl)
];

// TODO(compat): `routerModule` (`Module(provide: routerProviders)`) needs the
// AngularDart `Module` of the compatibility core; use [routerProviders].

/// The main [Router] providers when using hash routing.
///
/// The [routerProvidersHash] should be added to the app's root injector.
/// ```
/// @GenerateInjector([routerProvidersHash])
/// final InjectorFactory appInjector = ng.appInjector$Injector;
/// ...
/// runApp(ng.MyAppComponentNgFactory, createInjector: appInjector);
/// ```
const List<Provider> routerProvidersHash = [
  ClassProvider(LocationStrategy, createHashLocationStrategy),
  ClassProvider(PlatformLocation, createBrowserPlatformLocation),
  ClassProvider(Location, createLocation),
  ClassProvider(Router, createRouterImpl)
];

// TODO(compat): `routerHashModule` (`Module(provide: routerProvidersHash)`)
// needs the AngularDart `Module` of the compatibility core; use
// [routerProvidersHash].

// DI factories of the router services (the constructors of AngularDart's
// generated `@Injectable` factories). They run in an injection context.

/// Creates a [PathLocationStrategy] (`ClassProvider(LocationStrategy,
/// useClass: PathLocationStrategy)`).
LocationStrategy createPathLocationStrategy() => PathLocationStrategy(
    inject<PlatformLocation>(PlatformLocation),
    inject<String?>(appBaseHref, optional: true));

/// Creates a [HashLocationStrategy] (`ClassProvider(LocationStrategy,
/// useClass: HashLocationStrategy)`).
LocationStrategy createHashLocationStrategy() => HashLocationStrategy(
    inject<PlatformLocation>(PlatformLocation),
    inject<String?>(appBaseHref, optional: true));

/// Creates a [BrowserPlatformLocation] (`ClassProvider(PlatformLocation,
/// useClass: BrowserPlatformLocation)`).
PlatformLocation createBrowserPlatformLocation() => BrowserPlatformLocation();

/// Creates a [Location] (`ClassProvider(Location)`).
Location createLocation() => Location(inject<LocationStrategy>(LocationStrategy));

/// Creates a [RouterImpl] (`ClassProvider(Router, useClass: RouterImpl)`).
Router createRouterImpl() => RouterImpl(
    inject<Location>(Location), inject<RouterHook?>(RouterHook, optional: true));
