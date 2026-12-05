part of 'router_library.dart';

// Port of angular/packages/router/src/operators/check_guards.ts,
// operators/prioritized_guard_value.ts, utils/preactivation.ts and
// operators/resolve_data.ts.
//
// The RxJS pipelines are implemented with `FutureOr` so that synchronous
// guards and resolvers stay synchronous, and with the same subscription
// order, short-circuiting and error semantics:
// * guards of one route run "in parallel" (all started in order) and the
//   first non-`true` result in declaration order wins (prioritizedGuardValue);
// * an empty `Stream` result is "no value" ([_emptyResult]).

/// Marker for an observable that completed without emitting.
const Object _emptyResult = _Sentinel('EMPTY');

/// Marker for "no value yet" in [_prioritizedGuardValue].
const Object _initialValue = _Sentinel('INITIAL_VALUE');

class _Sentinel {
  const _Sentinel(this.name);
  final String name;
  @override
  String toString() => name;
}

/// Converts a guard/resolver return value (`MaybeAsync`) into a
/// `FutureOr`: Futures as is, Streams to their first value ([strict]:
/// `first()`, failing with [EmptyError] when empty; otherwise `take(1)`,
/// [_emptyResult] when empty).
FutureOr<Object?> _wrapGuardValue(Object? value, {required bool strict}) {
  if (value is Future) return value.then<Object?>((v) => v);
  if (value is Stream) return _firstOrEmpty(value, strict: strict);
  return value;
}

Future<Object?> _firstOrEmpty(Stream<Object?> stream, {required bool strict}) {
  final completer = Completer<Object?>();
  late StreamSubscription<Object?> sub;
  var done = false;
  sub = stream.listen((v) {
    if (done) return;
    done = true;
    sub.cancel();
    completer.complete(v);
  }, onError: (Object e, StackTrace st) {
    if (done) return;
    done = true;
    sub.cancel();
    completer.completeError(e, st);
  }, onDone: () {
    if (done) return;
    done = true;
    if (strict) {
      completer.completeError(EmptyError());
    } else {
      completer.complete(_emptyResult);
    }
  }, cancelOnError: true);
  return completer.future;
}

bool _isRedirect(Object? val) => val is UrlTree || val is RedirectCommand;

/// Port of `prioritizedGuardValue`: starts the guard [sources] in order
/// (like `combineLatest`) and returns the first non-`true` result in
/// declaration order once every preceding guard returned `true`.
/// `RedirectCommand` errors are converted to values. Returns
/// [_emptyResult] when every source completed and no decision was reached.
FutureOr<Object?> _prioritizedGuardValue(List<FutureOr<Object?> Function()> sources) {
  final n = sources.length;
  if (n == 0) return _emptyResult;
  final results = List<Object?>.filled(n, _initialValue);

  Object? decide() {
    for (final result in results) {
      if (result == true) continue;
      if (identical(result, _initialValue)) return _initialValue;
      if (result == false || _isRedirect(result)) return result;
    }
    return true;
  }

  Completer<Object?>? completer;
  var pending = 0;
  var decided = false;

  void onResult(int i, Object? v) {
    if (decided) return;
    pending--;
    if (!identical(v, _emptyResult)) results[i] = v;
    final d = decide();
    if (!identical(d, _initialValue)) {
      decided = true;
      completer!.complete(d);
    } else if (pending == 0) {
      decided = true;
      completer!.complete(_emptyResult);
    }
  }

  void onError(int i, Object e, StackTrace st) {
    if (decided) return;
    if (e is RedirectCommand) {
      onResult(i, e);
      return;
    }
    decided = true;
    completer!.completeError(e, st);
  }

  final futures = <int, Future<Object?>>{};
  for (var i = 0; i < n; i++) {
    if (i == n - 1) {
      // `startWith(INITIAL)` of the last source makes combineLatest emit
      // before the last guard is subscribed: a decision reached by the
      // synchronous results of the previous guards skips the last guard.
      final d = decide();
      if (!identical(d, _initialValue)) {
        _ignoreFutures(futures.values);
        return d;
      }
    }
    FutureOr<Object?> v;
    try {
      v = sources[i]();
    } on RedirectCommand catch (e) {
      v = e;
    } catch (e) {
      _ignoreFutures(futures.values);
      rethrow;
    }
    if (v is Future<Object?>) {
      futures[i] = v;
    } else if (!identical(v, _emptyResult)) {
      results[i] = v;
    }
  }
  final d = decide();
  if (!identical(d, _initialValue)) {
    _ignoreFutures(futures.values);
    return d;
  }
  if (futures.isEmpty) return _emptyResult;
  completer = Completer<Object?>();
  pending = futures.length;
  futures.forEach((i, f) {
    f.then((v) => onResult(i, v), onError: (Object e, StackTrace st) => onError(i, e, st));
  });
  return completer.future;
}

/// Swallows errors of futures whose results are no longer needed (RxJS
/// unsubscribes from them).
void _ignoreFutures(Iterable<Future<Object?>> futures) {
  for (final f in futures) {
    f.then<void>((_) {}, onError: (Object _, StackTrace __) {});
  }
}

// ----- utils/preactivation.ts -----

class _CanActivateCheck {
  _CanActivateCheck(this.path) : route = path[path.length - 1];
  final List<ActivatedRouteSnapshot> path;
  final ActivatedRouteSnapshot route;
}

class _CanDeactivateCheck {
  _CanDeactivateCheck(this.component, this.route);
  final Object? component;
  final ActivatedRouteSnapshot route;
}

/// The guards to run for a navigation (Angular's `Checks`).
class _Checks {
  final List<_CanDeactivateCheck> canDeactivateChecks = [];
  final List<_CanActivateCheck> canActivateChecks = [];
}

_Checks _getAllRouteGuards(RouterStateSnapshot future, RouterStateSnapshot? curr, ChildrenOutletContexts parentContexts) {
  final futureRoot = future.rootNode;
  final currRoot = curr?.rootNode;
  return _getChildRouteGuards(futureRoot, currRoot, parentContexts, [futureRoot.value], _Checks());
}

String _snapshotOutlet(ActivatedRouteSnapshot s) => s.outlet;

_Checks _getChildRouteGuards(TreeNode<ActivatedRouteSnapshot> futureNode, TreeNode<ActivatedRouteSnapshot>? currNode,
    ChildrenOutletContexts? contexts, List<ActivatedRouteSnapshot> futurePath, _Checks checks) {
  final prevChildren = nodeChildrenAsMap(currNode, _snapshotOutlet);
  // Process the children of the future route.
  for (final c in futureNode.children) {
    _getRouteGuards(c, prevChildren[c.value.outlet], contexts, [...futurePath, c.value], checks);
    prevChildren.remove(c.value.outlet);
  }
  // Process any children left from the current route (not active for the
  // future route).
  prevChildren.forEach((k, v) => _deactivateRouteAndItsChildrenChecks(v, contexts!.getContext(k), contexts, checks));
  return checks;
}

void _getRouteGuards(TreeNode<ActivatedRouteSnapshot> futureNode, TreeNode<ActivatedRouteSnapshot>? currNode,
    ChildrenOutletContexts? parentContexts, List<ActivatedRouteSnapshot> futurePath, _Checks checks) {
  final future = futureNode.value;
  final curr = currNode?.value;
  final context = parentContexts?.getContext(futureNode.value.outlet);
  // Reusing the node.
  if (curr != null && identical(future.routeConfig, curr.routeConfig)) {
    final shouldRun = _shouldRunGuardsAndResolvers(curr, future, future.routeConfig!.runGuardsAndResolvers);
    if (shouldRun) {
      checks.canActivateChecks.add(_CanActivateCheck(futurePath));
    } else {
      // We need to set the data.
      future.data = curr.data;
      future._resolvedData = curr._resolvedData;
    }
    // If we have a component, we need to go through an outlet.
    if (future.component != null) {
      _getChildRouteGuards(futureNode, currNode, context?.children, futurePath, checks);
    } else {
      // If we have a componentless route, we recurse but keep the same
      // outlet map.
      _getChildRouteGuards(futureNode, currNode, parentContexts, futurePath, checks);
    }
    if (shouldRun && context != null && context.outlet != null && context.outlet!.isActivated) {
      checks.canDeactivateChecks.add(_CanDeactivateCheck(context.outlet!.component, curr));
    }
  } else {
    if (curr != null) {
      _deactivateRouteAndItsChildrenChecks(currNode!, context, parentContexts, checks);
    }
    checks.canActivateChecks.add(_CanActivateCheck(futurePath));
    // If we have a component, we need to go through an outlet.
    if (future.component != null) {
      _getChildRouteGuards(futureNode, null, context?.children, futurePath, checks);
    } else {
      // If we have a componentless route, we recurse but keep the same
      // outlet map.
      _getChildRouteGuards(futureNode, null, parentContexts, futurePath, checks);
    }
  }
}

bool _shouldRunGuardsAndResolvers(
    ActivatedRouteSnapshot curr, ActivatedRouteSnapshot future, RunGuardsAndResolvers? mode) {
  final predicate = mode?.predicate;
  if (predicate != null) {
    return runInInjectionContext(future._environmentInjector, () => predicate(curr, future));
  }
  if (identical(mode, RunGuardsAndResolvers.pathParamsChange)) {
    return !equalPath(curr.url, future.url);
  } else if (identical(mode, RunGuardsAndResolvers.pathParamsOrQueryParamsChange)) {
    return !equalPath(curr.url, future.url) || !shallowEqual(curr.queryParams, future.queryParams);
  } else if (identical(mode, RunGuardsAndResolvers.always)) {
    return true;
  } else if (identical(mode, RunGuardsAndResolvers.paramsOrQueryParamsChange)) {
    return !equalParamsAndUrlSegments(curr, future) || !shallowEqual(curr.queryParams, future.queryParams);
  }
  // 'paramsChange' and default.
  return !equalParamsAndUrlSegments(curr, future);
}

void _deactivateRouteAndItsChildrenChecks(TreeNode<ActivatedRouteSnapshot> route, OutletContext? context,
    ChildrenOutletContexts? parentContexts, _Checks checks) {
  final children = nodeChildrenAsMap(route, _snapshotOutlet);
  final r = route.value;
  children.forEach((childName, node) {
    if (r.component == null) {
      _deactivateRouteAndItsChildrenChecks(node, parentContexts?.getContext(childName), parentContexts, checks);
    } else if (context != null) {
      _deactivateRouteAndItsChildrenChecks(node, context.children.getContext(childName), context.children, checks);
    } else {
      _deactivateRouteAndItsChildrenChecks(node, null, null, checks);
    }
  });
  if (r.component == null) {
    checks.canDeactivateChecks.add(_CanDeactivateCheck(null, r));
  } else if (context != null && context.outlet != null && context.outlet!.isActivated) {
    checks.canDeactivateChecks.add(_CanDeactivateCheck(context.outlet!.component, r));
  } else {
    checks.canDeactivateChecks.add(_CanDeactivateCheck(null, r));
  }
}

// ----- operators/check_guards.ts -----

/// Runs the canDeactivate then canActivate(Child) checks (Angular's
/// `checkGuards`); returns the guards result.
FutureOr<Object?> _checkGuards(
    _Checks guards, RouterStateSnapshot targetSnapshot, RouterStateSnapshot currentSnapshot, void Function(Event) forwardEvent) {
  if (guards.canDeactivateChecks.isEmpty && guards.canActivateChecks.isEmpty) return true;
  return thenOr<Object?, Object?>(_runCanDeactivateChecks(guards.canDeactivateChecks, targetSnapshot, currentSnapshot),
      (canDeactivate) {
    return canDeactivate == true
        ? _runCanActivateChecks(targetSnapshot, guards.canActivateChecks, forwardEvent)
        : canDeactivate;
  });
}

/// `from(checks).pipe(mergeMap(runCanDeactivate), first(r => r !== true, true))`.
FutureOr<Object?> _runCanDeactivateChecks(
    List<_CanDeactivateCheck> checks, RouterStateSnapshot futureRSS, RouterStateSnapshot currRSS) {
  if (checks.isEmpty) return true;
  final futures = <Future<Object?>>[];
  for (final check in checks) {
    final r = _runCanDeactivate(check.component, check.route, currRSS, futureRSS);
    if (r is Future<Object?>) {
      futures.add(r);
    } else if (!identical(r, _emptyResult) && r != true) {
      _ignoreFutures(futures);
      return r;
    }
  }
  if (futures.isEmpty) return true;
  return _firstNonTrue(futures);
}

/// Completes with the first result (in completion order) that is not
/// `true`, or `true` when all complete; fails on the first error.
Future<Object?> _firstNonTrue(List<Future<Object?>> futures) {
  final completer = Completer<Object?>();
  var remaining = futures.length;
  for (final f in futures) {
    f.then((v) {
      if (completer.isCompleted) return;
      remaining--;
      if (!identical(v, _emptyResult) && v != true) {
        completer.complete(v);
      } else if (remaining == 0) {
        completer.complete(true);
      }
    }, onError: (Object e, StackTrace st) {
      if (!completer.isCompleted) completer.completeError(e, st);
    });
  }
  return completer.future;
}

/// `from(checks).pipe(concatMap(...), first(r => r !== true, true))`.
FutureOr<Object?> _runCanActivateChecks(
    RouterStateSnapshot futureSnapshot, List<_CanActivateCheck> checks, void Function(Event) forwardEvent) {
  FutureOr<Object?> runFrom(int index) {
    for (var i = index; i < checks.length; i++) {
      final check = checks[i];
      final parent = check.route.parent;
      if (parent != null) forwardEvent(ChildActivationStart(parent));
      forwardEvent(ActivationStart(check.route));
      final childResult = _runCanActivateChild(futureSnapshot, check.path);
      if (childResult is Future<Object?>) {
        return childResult.then((r) {
          if (!identical(r, _emptyResult) && r != true) return r;
          return thenOr<Object?, Object?>(_runCanActivate(futureSnapshot, check.route), (r2) {
            if (!identical(r2, _emptyResult) && r2 != true) return r2;
            return runFrom(i + 1);
          });
        });
      }
      if (!identical(childResult, _emptyResult) && childResult != true) return childResult;
      final result = _runCanActivate(futureSnapshot, check.route);
      if (result is Future<Object?>) {
        return result.then((r) {
          if (!identical(r, _emptyResult) && r != true) return r;
          return runFrom(i + 1);
        });
      }
      if (!identical(result, _emptyResult) && result != true) return result;
    }
    return true;
  }

  return runFrom(0);
}

FutureOr<Object?> _runCanActivate(RouterStateSnapshot futureRSS, ActivatedRouteSnapshot futureARS) {
  final canActivate = futureARS.routeConfig?.canActivate;
  if (canActivate == null || canActivate.isEmpty) return true;
  return _prioritizedGuardValue([
    for (final guard in canActivate)
      () {
        final closestInjector = futureARS._environmentInjector;
        final guardVal = runInInjectionContext(closestInjector, () => guard(futureARS, futureRSS));
        return _wrapGuardValue(guardVal, strict: true);
      }
  ]);
}

FutureOr<Object?> _runCanActivateChild(RouterStateSnapshot futureRSS, List<ActivatedRouteSnapshot> path) {
  final futureARS = path[path.length - 1];
  final canActivateChildGuards = <ActivatedRouteSnapshot>[
    for (final p in path.sublist(0, path.length - 1).reversed)
      if (p.routeConfig?.canActivateChild != null && p.routeConfig!.canActivateChild!.isNotEmpty) p
  ];
  return _prioritizedGuardValue([
    for (final node in canActivateChildGuards)
      () => _prioritizedGuardValue([
            for (final guard in node.routeConfig!.canActivateChild!)
              () {
                final closestInjector = node._environmentInjector;
                final guardVal = runInInjectionContext(closestInjector, () => guard(futureARS, futureRSS));
                return _wrapGuardValue(guardVal, strict: true);
              }
          ])
  ]);
}

FutureOr<Object?> _runCanDeactivate(
    Object? component, ActivatedRouteSnapshot currARS, RouterStateSnapshot currRSS, RouterStateSnapshot futureRSS) {
  final canDeactivate = currARS.routeConfig?.canDeactivate;
  if (canDeactivate == null || canDeactivate.isEmpty) return true;
  return _prioritizedGuardValue([
    for (final guard in canDeactivate)
      () {
        final closestInjector = currARS._environmentInjector;
        // The guard is declared for a specific component type: dynamic call
        // (a mismatching component throws like a wrongly typed TS guard).
        final Function fn = guard;
        final guardVal =
            runInInjectionContext(closestInjector, () => Function.apply(fn, [component, currARS, currRSS, futureRSS]));
        return _wrapGuardValue(guardVal, strict: true);
      }
  ]);
}

/// Runs the `canLoad` guards of [route]; resolves to `true`/`false`, throws
/// a redirecting navigation error for `UrlTree`/`RedirectCommand`, or
/// [EmptyError] when no guard emitted.
FutureOr<bool> _runCanLoadGuards(EnvironmentInjector injector, Route route, List<UrlSegment> segments,
    UrlSerializer urlSerializer, AbortSignal? abortSignal) {
  final canLoad = route.canLoad;
  if (canLoad == null || canLoad.isEmpty) return true;
  final result = _prioritizedGuardValue([
    for (final guard in canLoad)
      () => _takeUntilAbort(
          _callGuard(() => runInInjectionContext(injector, () => guard(route, segments))), abortSignal)
  ]);
  return thenOr<Object?, bool>(result, (r) => _redirectIfUrlTree(urlSerializer, r));
}

/// Like RxJS `callGuard`: synchronous errors become an erroring result.
FutureOr<Object?> _callGuard(Object? Function() guardFn) {
  final Object? value;
  try {
    value = guardFn();
  } catch (e, st) {
    if (e is RedirectCommand) return e;
    return Future<Object?>.error(e, st);
  }
  return _wrapGuardValue(value, strict: false);
}

bool _redirectIfUrlTree(UrlSerializer urlSerializer, Object? result) {
  if (identical(result, _emptyResult)) throw EmptyError();
  if (result is bool) return result;
  throw redirectingNavigationError(urlSerializer, result!);
}

/// Runs the `canMatch` guards (Angular's `runCanMatchGuards`, followed by
/// `redirectIfUrlTree`).
FutureOr<bool> _runCanMatchGuards(EnvironmentInjector injector, Route route, List<UrlSegment> segments,
    UrlSerializer urlSerializer, PartialMatchRouteSnapshot currentSnapshot, AbortSignal abortSignal) {
  final canMatch = route.canMatch;
  if (canMatch == null || canMatch.isEmpty) return true;
  final result = _prioritizedGuardValue([
    for (final guard in canMatch)
      () => _takeUntilAbort(
          _callGuard(() => runInInjectionContext(injector, () => guard(route, segments, currentSnapshot))),
          abortSignal)
  ]);
  return thenOr<Object?, bool>(result, (r) => _redirectIfUrlTree(urlSerializer, r));
}

// ----- operators/resolve_data.ts -----

/// Runs the resolvers (Angular's `resolveData`). Returns false when a
/// resolver completed without a value (the navigation is then canceled).
FutureOr<bool> _resolveData(
    _Checks guards, RouterStateSnapshot targetSnapshot, ParamsInheritanceStrategy paramsInheritanceStrategy) {
  final canActivateChecks = guards.canActivateChecks;
  if (canActivateChecks.isEmpty) return true;
  // Sets iterate in insertion order, which preserves the route order.
  final routesWithResolversToRun = <ActivatedRouteSnapshot>{for (final c in canActivateChecks) c.route};
  final routesNeedingDataUpdates = <ActivatedRouteSnapshot>{};
  for (final route in routesWithResolversToRun) {
    if (routesNeedingDataUpdates.contains(route)) continue;
    // All descendants need resolved data updated because their inherited
    // data could change.
    routesNeedingDataUpdates.addAll(_flattenRouteTree(route));
  }
  final routes = routesNeedingDataUpdates.toList();
  var routesProcessed = 0;
  // `concatMap` over the routes; a route whose resolvers emitted nothing is
  // not counted, and the navigation is canceled at the end.
  FutureOr<bool> runFrom(int index) {
    for (var i = index; i < routes.length; i++) {
      final route = routes[i];
      if (routesWithResolversToRun.contains(route)) {
        final ran = _runResolve(route, targetSnapshot, paramsInheritanceStrategy);
        if (ran is Future<bool>) {
          return ran.then((r) {
            if (r) routesProcessed++;
            return runFrom(i + 1);
          });
        }
        if (ran) routesProcessed++;
      } else {
        route.data = _getInherited(route, route.parent, paramsInheritanceStrategy).resolve;
        routesProcessed++;
      }
    }
    return routesProcessed == routes.length;
  }

  return runFrom(0);
}

List<ActivatedRouteSnapshot> _flattenRouteTree(ActivatedRouteSnapshot route) =>
    [route, for (final child in route.children) ..._flattenRouteTree(child)];

/// Returns false when the resolvers of [futureARS] completed without data.
FutureOr<bool> _runResolve(
    ActivatedRouteSnapshot futureARS, RouterStateSnapshot futureRSS, ParamsInheritanceStrategy paramsInheritanceStrategy) {
  final config = futureARS.routeConfig;
  final ResolveData resolve;
  if (config != null && config.title != null && !hasStaticTitle(config)) {
    resolve = {...futureARS._resolve, RouteTitleKey: _titleResolver(config.title!)};
  } else {
    resolve = futureARS._resolve;
  }
  futureARS.data = _getInherited(futureARS, futureARS.parent, paramsInheritanceStrategy).resolve;
  return thenOr<Object?, bool>(_resolveNode(resolve, futureARS, futureRSS), (resolvedData) {
    if (identical(resolvedData, _emptyResult)) return false;
    final data = resolvedData! as Data;
    futureARS._resolvedData = data;
    futureARS.data = {...futureARS.data, ...data};
    return true;
  });
}

ResolveFn<Object?> _titleResolver(Object title) {
  if (title is Function) return title as ResolveFn<Object?>;
  throw ArgumentError.value(title, 'title', 'must be a String or a ResolveFn<String>');
}

/// Runs all resolvers of a node (`mergeMap` over keys, `first()` each):
/// data in completion order, [_emptyResult] when a resolver emitted
/// nothing.
FutureOr<Object?> _resolveNode(ResolveData resolve, ActivatedRouteSnapshot futureARS, RouterStateSnapshot futureRSS) {
  if (resolve.isEmpty) return <Object, Object?>{};
  final data = <Object, Object?>{};
  final pending = <Object, Future<Object?>>{};
  for (final entry in resolve.entries) {
    final key = entry.key;
    final closestInjector = futureARS._environmentInjector;
    final Object? resolverValue;
    try {
      resolverValue = runInInjectionContext(closestInjector, () => entry.value(futureARS, futureRSS));
    } catch (e) {
      _ignoreFutures(pending.values);
      rethrow;
    }
    final FutureOr<Object?> v;
    try {
      v = _wrapGuardValue(resolverValue, strict: true);
    } catch (e) {
      _ignoreFutures(pending.values);
      rethrow;
    }
    if (v is Future<Object?>) {
      pending[key] = v;
    } else {
      if (v is RedirectCommand) {
        _ignoreFutures(pending.values);
        throw redirectingNavigationError(const DefaultUrlSerializer(), v);
      }
      data[key] = v;
    }
  }
  if (pending.isEmpty) return data;
  final completer = Completer<Object?>();
  var remaining = pending.length;
  pending.forEach((key, f) {
    f.then((value) {
      if (completer.isCompleted) return;
      if (value is RedirectCommand) {
        completer.completeError(redirectingNavigationError(const DefaultUrlSerializer(), value));
        return;
      }
      data[key] = value;
      if (--remaining == 0) completer.complete(data);
    }, onError: (Object e, StackTrace st) {
      if (completer.isCompleted) return;
      if (isEmptyError(e)) {
        completer.complete(_emptyResult);
      } else {
        completer.completeError(e, st);
      }
    });
  });
  return completer.future;
}
