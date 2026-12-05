// Port of ng-devtools-backend/src/lib/router-tree/router-tree.ts. Read-only
// view of the router configuration (plus `navigateRoute`).
import '../../core/debug/debug.dart' show debugClassNameOfToken;
import '../../core/di/injector.dart';
import '../../core/view/view.dart' show ComponentDef;
import '../../router/router_library.dart' as r;
import '../protocol/messages.dart' as p;
import 'injector_tree.dart' show valueToLabel;
import 'state_serializer.dart' show sanitizeObject;

/// The router of the application of [injector], if it uses one (Angular's
/// `ɵgetRouterInstance`). The Router is only injectable after
/// `provideRouter`, so this never creates one for router-less apps.
r.Router? getRouterInstance(Injector injector) {
  try {
    return injector.get<r.Router?>(r.Router, optional: true);
  } on Object {
    return null;
  }
}

/// Navigates [router] to [url] (Angular's `ɵnavigateByUrl`).
void navigateByUrl(r.Router router, String url) {
  router.navigateByUrl(url);
}

Set<r.Route> _activeRouteConfigs(r.Router router) {
  final out = Set<r.Route>.identity();
  void collect(r.ActivatedRoute route) {
    final config = route.routeConfig;
    if (config != null) out.add(config);
    for (final child in route.children) {
      collect(child);
    }
  }

  try {
    collect(router.routerState.root);
  } on Object {
    // No navigation yet.
  }
  return out;
}

/// The route tree of [router] (Angular's `parseRoutes`).
p.Route parseRoutes(r.Router router) {
  const rootName = 'App Root';
  final active = _activeRouteConfigs(router);
  return p.Route(
    component: rootName,
    path: rootName,
    children: _assignChildrenToParent(null, router.config, active),
    isAux: false,
    isLazy: false,
    isActive: true,
  );
}

/// Name of a Dart function for display. Dart functions carry no `name`;
/// the closure's `toString()` names top-level/static tear-offs in VM and
/// unminified dart2js builds.
String functionName(Function fn, [String? defaultName]) {
  final s = fn.toString();
  final m = RegExp(r"Function '([^']+)'").firstMatch(s) ?? RegExp(r"Closure '([^']+)'").firstMatch(s);
  var name = m?.group(1) ?? '';
  final at = name.indexOf('@');
  if (at > 0) name = name.substring(0, at);
  if (name.isEmpty || name.contains('_closure') || name == '<anonymous closure>' || name == defaultName) {
    return '[Function]';
  }
  return name;
}

String _componentName(ComponentDef<Object?> def) => def.debugInfo?.className ?? debugClassNameOfToken(def.type);

String _childRouteName(r.Route child) {
  final component = child.component;
  if (component != null) return _componentName(component);
  if (child.loadChildren != null || child.loadComponent != null) return '${child.path} [Lazy]';
  return 'no-name-route';
}

String? _propertyName(Object? value, String property) {
  if (value == null) return null;
  if (value is Function) return functionName(value, property);
  return '$value';
}

List<String> _guardNames(List<Object?>? guards) => [
      for (final g in guards ?? const <Object?>[])
        if (g is Function) functionName(g) else valueToLabel(g)
    ];

List<String> _providerNames(List<Object>? providers) => [
      for (final pr in providers ?? const <Object>[])
        if (pr is Provider) valueToLabel(pr.provide) else valueToLabel(pr)
    ];

List<p.Route> _assignChildrenToParent(String? parentPath, List<r.Route> children, Set<r.Route> active) {
  return [
    for (final child in children)
      () {
        final loaded = r.getLoadedRoutes(child);
        final descendants = loaded ?? child.children;
        final pathFragment = child.outlet != null ? '(${child.outlet}:${child.path})' : child.path;
        final routePath = '${parentPath ?? ''}/$pathFragment'.split('//').join('/');
        final route = p.Route(
          pathMatch: child.pathMatch?.name,
          component: _childRouteName(child),
          canActivateGuards: _guardNames(child.canActivate),
          canActivateChildGuards: _guardNames(child.canActivateChild),
          canMatchGuards: _guardNames(child.canMatch),
          canDeactivateGuards: _guardNames(child.canDeactivate),
          providers: _providerNames(child.providers),
          path: routePath,
          isAux: child.outlet != null,
          isLazy: child.loadChildren != null || child.loadComponent != null,
          isActive: active.contains(child),
        );
        if (child.title != null) route.title = _propertyName(child.title, 'title');
        if (child.redirectTo != null) route.redirectTo = _propertyName(child.redirectTo, 'redirectTo');
        if (child.matcher != null) {
          route.matcher = _propertyName(child.matcher, 'matcher');
          route.path = '[Matcher]';
        }
        if (child.runGuardsAndResolvers != null) route.runGuardsAndResolvers = '${child.runGuardsAndResolvers}';
        if (descendants != null) route.children = _assignChildrenToParent(route.path, descendants, active);
        final resolve = child.resolve;
        if (resolve != null) {
          route.resolvers = {for (final e in resolve.entries) '${e.key}': functionName(e.value)};
        }
        final data = child.data;
        if (data != null) route.data = (sanitizeObject(data) as Map).cast<String, Object?>();
        return route;
      }()
  ];
}
