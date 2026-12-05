// Registration of the `providedIn: 'root'` services of the router (Angular
// declares them with `@Injectable({providedIn: 'root'})`).
part of 'router_library.dart';

bool _routerInjectablesRegistered = false;

/// Registers the root-provided services of the router (and of `Location`)
/// in the injectable registry. Called by [provideRouter]; idempotent.
///
/// Services can be overridden by providing them explicitly (e.g.
/// `ClassProvider(RouteReuseStrategy, MyStrategy.new)`).
// TODO(core): hand-written framework services have no compiler-generated
// registration; core could register library injectables at bootstrap.
void ensureRouterInjectables() {
  if (_routerInjectablesRegistered) return;
  _routerInjectablesRegistered = true;
  ensureLocationInjectables();
  registerInjectable(const InjectableDef<Router>(token: Router, factory: Router.new));
  registerInjectable(InjectableDef<UrlSerializer>(token: UrlSerializer, factory: () => const DefaultUrlSerializer()));
  registerInjectable(
      const InjectableDef<ChildrenOutletContexts>(token: ChildrenOutletContexts, factory: ChildrenOutletContexts.fromInjector));
  registerInjectable(const InjectableDef<RouterConfigLoader>(token: RouterConfigLoader, factory: RouterConfigLoader.new));
  registerInjectable(
      const InjectableDef<NavigationTransitions>(token: NavigationTransitions, factory: NavigationTransitions.new));
  registerInjectable(const InjectableDef<StateManager>(token: StateManager, factory: HistoryStateManager.new));
  registerInjectable(
      const InjectableDef<RouteReuseStrategy>(token: RouteReuseStrategy, factory: DefaultRouteReuseStrategy.new));
  registerInjectable(
      const InjectableDef<TitleStrategy>(token: TitleStrategy, factory: DefaultTitleStrategy.fromInjector));
  registerInjectable(
      InjectableDef<UrlHandlingStrategy>(token: UrlHandlingStrategy, factory: () => const DefaultUrlHandlingStrategy()));
  registerInjectable(
      const InjectableDef<ReactiveRouterState>(token: ReactiveRouterState, factory: ReactiveRouterState.new));
  registerInjectable(const InjectableDef<RouterPreloader>(token: RouterPreloader, factory: RouterPreloader.new));
  registerInjectable(const InjectableDef<PreloadAllModules>(token: PreloadAllModules, factory: PreloadAllModules.new));
  registerInjectable(const InjectableDef<NoPreloading>(token: NoPreloading, factory: NoPreloading.new));
}
