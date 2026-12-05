part of 'router_library.dart';

// Port of angular/packages/router/src/recognize.ts,
// apply_redirects.ts and utils/config_matching.ts.

// ----- utils/config_matching.ts -----

class _MatchResult {
  const _MatchResult(
      this.matched, this.consumedSegments, this.remainingSegments, this.parameters, this.positionalParamSegments);

  final bool matched;
  final List<UrlSegment> consumedSegments;
  final List<UrlSegment> remainingSegments;
  final Params parameters;
  final Map<String, UrlSegment> positionalParamSegments;
}

_MatchResult _noMatchResult() => const _MatchResult(false, [], [], {}, {});

FutureOr<_MatchResult> _matchWithChecks(
    UrlSegmentGroup segmentGroup,
    Route route,
    List<UrlSegment> segments,
    EnvironmentInjector injector,
    UrlSerializer urlSerializer,
    ActivatedRouteSnapshot Function(_MatchResult result) createSnapshot,
    AbortSignal abortSignal) {
  final result = _match(segmentGroup, route, segments);
  if (!result.matched || route.canMatch == null || route.canMatch!.isEmpty) return result;
  final currentSnapshot = createPreMatchRouteSnapshot(createSnapshot(result));
  final routeInjector = getOrCreateRouteInjectorIfNeeded(route, injector);
  return thenOr<bool, _MatchResult>(
      _runCanMatchGuards(routeInjector, route, segments, urlSerializer, currentSnapshot, abortSignal),
      (v) => v == true ? result : _noMatchResult());
}

_MatchResult _match(UrlSegmentGroup segmentGroup, Route route, List<UrlSegment> segments) {
  if (route.path == '') {
    if (route.pathMatch == PathMatch.full && (segmentGroup.hasChildren() || segments.isNotEmpty)) {
      return _noMatchResult();
    }
    return _MatchResult(true, const [], segments, const {}, const {});
  }
  final matcher = route.matcher ?? defaultUrlMatcher;
  final res = matcher(segments, segmentGroup, route);
  if (res == null) return _noMatchResult();
  final posParams = <String, Object?>{};
  res.posParams?.forEach((k, v) => posParams[k] = v.path);
  final Params parameters = res.consumed.isNotEmpty
      ? {...posParams, ...res.consumed[res.consumed.length - 1].parameters}
      : posParams;
  return _MatchResult(true, res.consumed, segments.sublist(res.consumed.length), parameters, res.posParams ?? {});
}

class _Split {
  const _Split(this.segmentGroup, this.slicedSegments);
  final UrlSegmentGroup segmentGroup;
  final List<UrlSegment> slicedSegments;
}

_Split _split(
    UrlSegmentGroup segmentGroup, List<UrlSegment> consumedSegments, List<UrlSegment> slicedSegments, Routes config) {
  if (slicedSegments.isNotEmpty && _containsEmptyPathMatchesWithNamedOutlets(segmentGroup, slicedSegments, config)) {
    final s = UrlSegmentGroup(
        consumedSegments, _createChildrenForEmptyPaths(config, UrlSegmentGroup(slicedSegments, segmentGroup.children)));
    return _Split(s, const []);
  }
  if (slicedSegments.isEmpty && _containsEmptyPathMatches(segmentGroup, slicedSegments, config)) {
    final s = UrlSegmentGroup(segmentGroup.segments,
        _addEmptyPathsToChildrenIfNeeded(segmentGroup, slicedSegments, config, segmentGroup.children));
    return _Split(s, slicedSegments);
  }
  final s = UrlSegmentGroup(segmentGroup.segments, segmentGroup.children);
  return _Split(s, slicedSegments);
}

Map<String, UrlSegmentGroup> _addEmptyPathsToChildrenIfNeeded(UrlSegmentGroup segmentGroup,
    List<UrlSegment> slicedSegments, Routes routes, Map<String, UrlSegmentGroup> children) {
  final res = <String, UrlSegmentGroup>{};
  for (final r in routes) {
    if (_emptyPathMatch(segmentGroup, slicedSegments, r) && children[getOutlet(r)] == null) {
      res[getOutlet(r)] = UrlSegmentGroup([], {});
    }
  }
  return {...children, ...res};
}

Map<String, UrlSegmentGroup> _createChildrenForEmptyPaths(Routes routes, UrlSegmentGroup primarySegment) {
  final res = <String, UrlSegmentGroup>{PRIMARY_OUTLET: primarySegment};
  for (final r in routes) {
    if (r.path == '' && getOutlet(r) != PRIMARY_OUTLET) {
      res[getOutlet(r)] = UrlSegmentGroup([], {});
    }
  }
  return res;
}

bool _containsEmptyPathMatchesWithNamedOutlets(
        UrlSegmentGroup segmentGroup, List<UrlSegment> slicedSegments, Routes routes) =>
    routes.any((r) => _emptyPathMatch(segmentGroup, slicedSegments, r) && getOutlet(r) != PRIMARY_OUTLET);

bool _containsEmptyPathMatches(UrlSegmentGroup segmentGroup, List<UrlSegment> slicedSegments, Routes routes) =>
    routes.any((r) => _emptyPathMatch(segmentGroup, slicedSegments, r));

bool _emptyPathMatch(UrlSegmentGroup segmentGroup, List<UrlSegment> slicedSegments, Route r) {
  if ((segmentGroup.hasChildren() || slicedSegments.isNotEmpty) && r.pathMatch == PathMatch.full) return false;
  return r.path == '';
}

bool _noLeftoversInUrl(UrlSegmentGroup segmentGroup, List<UrlSegment> segments, String outlet) =>
    segments.isEmpty && !segmentGroup.hasChildren();

// ----- apply_redirects.ts -----

class _AbsoluteRedirect {
  _AbsoluteRedirect(this.urlTree);
  final UrlTree urlTree;
}

Never _namedOutletsRedirect(String redirectTo) => throw RuntimeError(
    RouterErrorCode.namedOutletRedirect, "Only absolute redirects can have named outlets. redirectTo: '$redirectTo'");

Never _canLoadFails(Route route) => throw navigationCancelingError(
    "Cannot load children because the guard of the route \"path: '${route.path}'\" returned false",
    NavigationCancellationCode.GuardRejected);

class _ApplyRedirects {
  _ApplyRedirects(this.urlSerializer, this.urlTree);

  final UrlSerializer urlSerializer;
  final UrlTree urlTree;

  List<UrlSegment> lineralizeSegments(Route route, UrlTree urlTree) {
    var res = <UrlSegment>[];
    var c = urlTree.root;
    while (true) {
      res = [...res, ...c.segments];
      if (c.numberOfChildren == 0) return res;
      if (c.numberOfChildren > 1 || c.children[PRIMARY_OUTLET] == null) {
        _namedOutletsRedirect('${route.redirectTo}');
      }
      c = c.children[PRIMARY_OUTLET]!;
    }
  }

  Future<Object> applyRedirectCommands(List<UrlSegment> segments, Object redirectTo,
      Map<String, UrlSegment> posParams, PartialMatchRouteSnapshot currentSnapshot, Injector injector) async {
    final redirect = await _getRedirectResult(redirectTo, currentSnapshot, injector);
    if (redirect is UrlTree) return _AbsoluteRedirect(redirect);
    final redirectStr = redirect as String;
    final newTree = applyRedirectCreateUrlTree(redirectStr, urlSerializer.parse(redirectStr), segments, posParams);
    if (redirectStr.startsWith('/')) return _AbsoluteRedirect(newTree);
    return newTree;
  }

  UrlTree applyRedirectCreateUrlTree(
      String redirectTo, UrlTree urlTree, List<UrlSegment> segments, Map<String, UrlSegment> posParams) {
    final newRoot = createSegmentGroup(redirectTo, urlTree.root, segments, posParams);
    return UrlTree(newRoot, createQueryParams(urlTree.queryParams, this.urlTree.queryParams), urlTree.fragment);
  }

  Params createQueryParams(Params redirectToParams, Params actualParams) {
    final res = <String, Object?>{};
    redirectToParams.forEach((k, v) {
      final copySourceValue = v is String && v.startsWith(':');
      if (copySourceValue) {
        final sourceName = v.substring(1);
        res[k] = actualParams[sourceName];
      } else {
        res[k] = v;
      }
    });
    return res;
  }

  UrlSegmentGroup createSegmentGroup(
      String redirectTo, UrlSegmentGroup group, List<UrlSegment> segments, Map<String, UrlSegment> posParams) {
    final updatedSegments = createSegments(redirectTo, group.segments, segments, posParams);
    final children = <String, UrlSegmentGroup>{};
    group.children.forEach((name, child) {
      children[name] = createSegmentGroup(redirectTo, child, segments, posParams);
    });
    return UrlSegmentGroup(updatedSegments, children);
  }

  List<UrlSegment> createSegments(String redirectTo, List<UrlSegment> redirectToSegments,
          List<UrlSegment> actualSegments, Map<String, UrlSegment> posParams) =>
      [
        for (final s in redirectToSegments)
          s.path.startsWith(':') ? findPosParam(redirectTo, s, posParams) : findOrReturn(s, actualSegments)
      ];

  UrlSegment findPosParam(String redirectTo, UrlSegment redirectToUrlSegment, Map<String, UrlSegment> posParams) {
    final pos = posParams[redirectToUrlSegment.path.substring(1)];
    if (pos == null) {
      throw RuntimeError(RouterErrorCode.missingRedirect,
          "Cannot redirect to '$redirectTo'. Cannot find '${redirectToUrlSegment.path}'.");
    }
    return pos;
  }

  UrlSegment findOrReturn(UrlSegment redirectToUrlSegment, List<UrlSegment> actualSegments) {
    var idx = 0;
    for (final s in actualSegments) {
      if (s.path == redirectToUrlSegment.path) {
        actualSegments.removeRange(idx, actualSegments.length);
        return s;
      }
      idx++;
    }
    return redirectToUrlSegment;
  }
}

Future<Object> _getRedirectResult(Object redirectTo, PartialMatchRouteSnapshot currentSnapshot, Injector injector) async {
  if (redirectTo is String) return redirectTo;
  final redirectToFn = redirectTo as RedirectFunction;
  final value = runInInjectionContext(injector, () => redirectToFn(currentSnapshot));
  final result = await _wrapGuardValue(value, strict: true);
  return result!;
}

// ----- recognize.ts -----

class _NoLeftoversInUrl {
  const _NoLeftoversInUrl();
}

class _NoMatch {
  _NoMatch([this.segmentGroup]);
  final UrlSegmentGroup? segmentGroup;
}

/// The recognized state and the URL after redirects.
class _Recognized {
  _Recognized(this.state, this.tree);
  final RouterStateSnapshot state;
  final UrlTree tree;
}

Future<_Recognized> _recognize(
        EnvironmentInjector injector,
        RouterConfigLoader configLoader,
        ComponentDef<Object?>? rootComponentType,
        Routes config,
        UrlTree urlTree,
        UrlSerializer urlSerializer,
        ParamsInheritanceStrategy paramsInheritanceStrategy,
        AbortSignal abortSignal) =>
    _Recognizer(injector, configLoader, rootComponentType, config, urlTree, paramsInheritanceStrategy, urlSerializer,
            abortSignal)
        .recognize();

const int _maxAllowedRedirects = 31;

class _Recognizer {
  _Recognizer(this.injector, this.configLoader, this.rootComponentType, this.config, this.urlTree,
      this.paramsInheritanceStrategy, this.urlSerializer, this.abortSignal)
      : applyRedirects = _ApplyRedirects(urlSerializer, urlTree),
        queryParams = Map<String, Object?>.unmodifiable({...urlTree.queryParams});

  final EnvironmentInjector injector;
  final RouterConfigLoader configLoader;
  final ComponentDef<Object?>? rootComponentType;
  final Routes config;
  UrlTree urlTree;
  final ParamsInheritanceStrategy paramsInheritanceStrategy;
  final UrlSerializer urlSerializer;
  final AbortSignal abortSignal;

  final _ApplyRedirects applyRedirects;
  int absoluteRedirectCount = 0;
  bool allowRedirects = true;

  /// Query params are shared by all snapshots (one frozen copy).
  Params queryParams;

  RuntimeError _noMatchError(_NoMatch e) =>
      RuntimeError(RouterErrorCode.noMatch, "Cannot match any routes. URL Segment: '${e.segmentGroup}'");

  Future<_Recognized> recognize() async {
    final rootSegmentGroup = _split(urlTree.root, [], [], config).segmentGroup;
    final matched = await _matchRoot(rootSegmentGroup);
    final rootNode = TreeNode<ActivatedRouteSnapshot>(matched.$2, matched.$1);
    final routeState = RouterStateSnapshot('', rootNode);
    final tree = createUrlTreeFromSnapshot(matched.$2, [], urlTree.queryParams, urlTree.fragment);
    // `createUrlTreeFromSnapshot` will not retain the query params because
    // the snapshot has none; the original object must be kept.
    tree.queryParams = urlTree.queryParams;
    routeState.url = urlSerializer.serialize(tree);
    return _Recognized(routeState, tree);
  }

  Future<(List<TreeNode<ActivatedRouteSnapshot>>, ActivatedRouteSnapshot)> _matchRoot(
      UrlSegmentGroup rootSegmentGroup) async {
    // Use Map.unmodifiable to prevent in-place mutation of the params.
    final rootSnapshot = ActivatedRouteSnapshot([], const {}, queryParams, urlTree.fragment, const {}, PRIMARY_OUTLET,
        rootComponentType, null, const {}, injector);
    final children = await processSegmentGroup(injector, config, rootSegmentGroup, PRIMARY_OUTLET, rootSnapshot);
    if (children is _AbsoluteRedirect) {
      absoluteRedirectCount++;
      // An absolute redirect restarts the matching with the new URL.
      if (absoluteRedirectCount > _maxAllowedRedirects) {
        if (ngDevModeEnabled) {
          throw RuntimeError(RouterErrorCode.infiniteRedirect,
              "Detected possible infinite redirect when redirecting from '$urlTree' to '${children.urlTree}'.");
        }
        allowRedirects = false;
      }
      urlTree = children.urlTree;
      queryParams = Map<String, Object?>.unmodifiable({...urlTree.queryParams});
      return _matchRoot(children.urlTree.root);
    }
    if (children is _NoMatch) throw _noMatchError(children);
    return (children as List<TreeNode<ActivatedRouteSnapshot>>, rootSnapshot);
  }

  /// Returns `List<TreeNode>`, [_NoMatch] or [_AbsoluteRedirect].
  Future<Object> processSegmentGroup(EnvironmentInjector injector, Routes config, UrlSegmentGroup segmentGroup,
      String outlet, ActivatedRouteSnapshot parentRoute) async {
    if (segmentGroup.segments.isEmpty && segmentGroup.hasChildren()) {
      return processChildren(injector, config, segmentGroup, parentRoute);
    }
    final child = await processSegment(injector, config, segmentGroup, segmentGroup.segments, outlet, true, parentRoute);
    if (child is _NoMatch || child is _AbsoluteRedirect) return child;
    return child is TreeNode<ActivatedRouteSnapshot> ? [child] : <TreeNode<ActivatedRouteSnapshot>>[];
  }

  /// Matches every child outlet in order (primary first).
  Future<Object> processChildren(EnvironmentInjector injector, Routes config, UrlSegmentGroup segmentGroup,
      ActivatedRouteSnapshot parentRoute) async {
    // Expand outlets one at a time, starting with the primary outlet. We
    // need to do it this way because the primary outlet can do absolute
    // redirects which would affect the other outlets.
    final childOutlets = <String>[];
    for (final child in segmentGroup.children.keys) {
      if (child == 'primary') {
        childOutlets.insert(0, child);
      } else {
        childOutlets.add(child);
      }
    }
    final children = <TreeNode<ActivatedRouteSnapshot>>[];
    for (final childOutlet in childOutlets) {
      final child = segmentGroup.children[childOutlet]!;
      // Sort the config so that routes with outlets that match the one
      // being activated appear first, followed by routes for other outlets,
      // which might match if they have an empty path.
      final sortedConfig = sortByMatchingOutlets(config, childOutlet);
      final outletChild =
          await processSegment(injector, sortedConfig, child, child.segments, childOutlet, true, parentRoute);
      if (outletChild is _NoMatch || outletChild is _AbsoluteRedirect) return outletChild;
      if (outletChild is TreeNode<ActivatedRouteSnapshot>) children.add(outletChild);
    }
    // Because we may have matched two outlets to the same empty path
    // segment, we can have multiple activated results for the same outlet.
    // We should merge the children of these results so the final return
    // value is only one `TreeNode` per outlet.
    final mergedChildren = _mergeEmptyPathMatches(children);
    _sortActivatedRouteSnapshots(mergedChildren);
    return mergedChildren;
  }

  /// Returns a `TreeNode`, [_NoLeftoversInUrl], [_NoMatch] or
  /// [_AbsoluteRedirect].
  Future<Object> processSegment(EnvironmentInjector injector, Routes routes, UrlSegmentGroup segmentGroup,
      List<UrlSegment> segments, String outlet, bool allowRedirects, ActivatedRouteSnapshot parentRoute) async {
    for (final r in routes) {
      try {
        final result = await processSegmentAgainstRoute(
            r._injector ?? injector, routes, r, segmentGroup, segments, outlet, allowRedirects, parentRoute);
        if (result is _NoMatch) continue;
        return result;
      } catch (e) {
        if (isEmptyError(e)) continue;
        rethrow;
      }
    }
    if (_noLeftoversInUrl(segmentGroup, segments, outlet)) return const _NoLeftoversInUrl();
    return _NoMatch(segmentGroup);
  }

  Future<Object> processSegmentAgainstRoute(
      EnvironmentInjector injector,
      Routes routes,
      Route route,
      UrlSegmentGroup rawSegment,
      List<UrlSegment> segments,
      String outlet,
      bool allowRedirects,
      ActivatedRouteSnapshot parentRoute) async {
    // We allow matches to empty paths when the outlets differ so we can
    // match a url like `/(b:b)` to a config like
    // * `{path: '', children: [{path: 'b', outlet: 'b'}]}`
    // or even
    // * `{path: '', outlet: 'a', children: [{path: 'b', outlet: 'b'}]`
    //
    // The exception here is when the segment outlet is for the primary
    // outlet. This would result in a match inside the named outlet because
    // all children there are written as primary outlets. So we need to
    // prevent child named outlet matches in a url like `/b` in a config
    // like
    // * `{path: '', outlet: 'x' children: [{path: 'b'}]}`
    // This should only match if the url is `/(x:b)`.
    if (getOutlet(route) != outlet &&
        (outlet == PRIMARY_OUTLET ||
            !_emptyPathMatch(rawSegment, segments, route) ||
            ((route.children == null || route.children!.isEmpty) && route.loadChildren == null) ||
            (segments.isEmpty && !rawSegment.hasChildren()))) {
      return _NoMatch();
    }
    if (route.redirectTo == null) {
      return matchSegmentAgainstRoute(injector, rawSegment, route, segments, outlet, parentRoute);
    }
    if (this.allowRedirects && allowRedirects) {
      return expandSegmentAgainstRouteUsingRedirect(
          injector, rawSegment, routes, route, segments, outlet, parentRoute);
    }
    return _NoMatch();
  }

  Future<Object> expandSegmentAgainstRouteUsingRedirect(
      EnvironmentInjector injector,
      UrlSegmentGroup segmentGroup,
      Routes routes,
      Route route,
      List<UrlSegment> segments,
      String outlet,
      ActivatedRouteSnapshot parentRoute) async {
    final m = _match(segmentGroup, route, segments);
    if (!m.matched) return _NoMatch();
    final currentSnapshot = _createSnapshot(injector, route, segments, m.parameters, parentRoute);
    abortSignal.throwIfAborted();
    final newTree = await applyRedirects.applyRedirectCommands(m.consumedSegments, route.redirectTo!,
        m.positionalParamSegments, createPreMatchRouteSnapshot(currentSnapshot), injector);
    if (newTree is _AbsoluteRedirect) return newTree;
    // We parsed the `redirectTo` and know it is not absolute, so the
    // returned `UrlTree` must be relative.
    final newSegments = applyRedirects.lineralizeSegments(route, newTree as UrlTree);
    return processSegment(
        injector, routes, segmentGroup, [...newSegments, ...m.remainingSegments], outlet, false, parentRoute);
  }

  ActivatedRouteSnapshot _createSnapshot(EnvironmentInjector injector, Route route, List<UrlSegment> segments,
      Params parameters, ActivatedRouteSnapshot parentRoute) {
    final snapshot = ActivatedRouteSnapshot(segments, parameters, queryParams, urlTree.fragment, _getData(route),
        getOutlet(route), route.component ?? route._loadedComponent, route, _getResolve(route), injector);
    final inherited = _getInherited(snapshot, parentRoute, paramsInheritanceStrategy);
    snapshot.params = inherited.params;
    snapshot.data = inherited.data;
    return snapshot;
  }

  Future<Object> matchSegmentAgainstRoute(EnvironmentInjector injector, UrlSegmentGroup rawSegment, Route route,
      List<UrlSegment> segments, String outlet, ActivatedRouteSnapshot parentRoute) async {
    abortSignal.throwIfAborted();
    ActivatedRouteSnapshot createSnapshot(_MatchResult result) =>
        _createSnapshot(injector, route, result.consumedSegments, result.parameters, parentRoute);
    final result = await _matchWithChecks(
        rawSegment, route, segments, injector, urlSerializer, createSnapshot, abortSignal);
    if (route.path == '**') {
      // Prior versions of the route matching algorithm would stop matching
      // at the wildcard route. We should investigate a better strategy for
      // any existing children. Otherwise, these children are unmatched and
      // the route state contains unmatched segments.
      rawSegment.children = {};
    }
    if (!result.matched) return _NoMatch();
    // If the route has an injector created from providers, we should start
    // using that.
    injector = getOrCreateRouteInjectorIfNeeded(route, injector);
    final childConfig = await _getChildConfig(injector, route, segments);
    final childInjector = childConfig.injector ?? injector;
    final snapshot = _createSnapshot(injector, route, result.consumedSegments, result.parameters, parentRoute);
    final matchedOnOutlet = getOutlet(route) == outlet;
    // If we matched a config due to empty path match on a different outlet,
    // we need to continue passing the current outlet for the segment rather
    // than switch to PRIMARY. Note that we switch to primary when we have a
    // match because outlet configs look like this: {path: 'a', outlet: 'a',
    // children: [{path: 'b', component: B}, {path: 'c', component: C}]}.
    // Notice that the children of the named outlet are configured with the
    // primary outlet.
    final split = matchedOnOutlet
        ? _split(rawSegment, result.consumedSegments, result.remainingSegments, childConfig.routes)
        : _Split(rawSegment, result.remainingSegments);
    final segmentGroup = split.segmentGroup;
    final slicedSegments = split.slicedSegments;
    if (matchedOnOutlet && slicedSegments.isEmpty && segmentGroup.hasChildren()) {
      final children = await processChildren(childInjector, childConfig.routes, segmentGroup, snapshot);
      if (children is _NoMatch || children is _AbsoluteRedirect) return children;
      return TreeNode<ActivatedRouteSnapshot>(snapshot, children as List<TreeNode<ActivatedRouteSnapshot>>);
    }
    if (matchedOnOutlet && childConfig.routes.isEmpty && slicedSegments.isEmpty) {
      return TreeNode<ActivatedRouteSnapshot>(snapshot, []);
    }
    final child = await processSegment(childInjector, childConfig.routes, segmentGroup, slicedSegments,
        matchedOnOutlet ? PRIMARY_OUTLET : outlet, true, snapshot);
    if (child is _NoMatch || child is _AbsoluteRedirect) return child;
    if (!matchedOnOutlet && child is! TreeNode<ActivatedRouteSnapshot>) return _NoMatch();
    return TreeNode<ActivatedRouteSnapshot>(
        snapshot, child is TreeNode<ActivatedRouteSnapshot> ? [child] : <TreeNode<ActivatedRouteSnapshot>>[]);
  }

  Future<LoadedRouterConfig> _getChildConfig(EnvironmentInjector injector, Route route, List<UrlSegment> segments) async {
    final children = route.children;
    if (children != null) {
      // The children belong to the same module.
      return LoadedRouterConfig(children, injector);
    }
    if (route.loadChildren != null) {
      // Lazy children belong to the loaded module.
      final loaded = route._loadedRoutes;
      if (loaded != null) return LoadedRouterConfig(loaded, route._loadedInjector);
      abortSignal.throwIfAborted();
      final shouldLoadResult = await _runCanLoadGuards(injector, route, segments, urlSerializer, abortSignal);
      if (shouldLoadResult) {
        final cfg = await configLoader.loadChildren(injector, route);
        abortSignal.throwIfAborted();
        route._loadedRoutes = cfg.routes;
        route._loadedInjector = cfg.injector;
        return cfg;
      }
      _canLoadFails(route);
    }
    return LoadedRouterConfig(const [], injector);
  }
}

void _sortActivatedRouteSnapshots(List<TreeNode<ActivatedRouteSnapshot>> nodes) {
  nodes.sort((a, b) {
    if (a.value.outlet == PRIMARY_OUTLET) return -1;
    if (b.value.outlet == PRIMARY_OUTLET) return 1;
    return a.value.outlet.compareTo(b.value.outlet);
  });
}

bool _hasEmptyPathConfig(TreeNode<ActivatedRouteSnapshot> node) => node.value.routeConfig?.path == '';

/// Finds `TreeNode`s with matching empty path route configs and merges them
/// into `TreeNode` with the children from each duplicate. This is necessary
/// because different outlets can match a single empty path route config and
/// the results need to then be merged.
List<TreeNode<ActivatedRouteSnapshot>> _mergeEmptyPathMatches(List<TreeNode<ActivatedRouteSnapshot>> nodes) {
  final result = <TreeNode<ActivatedRouteSnapshot>>[];
  // The set of nodes which contain children that were merged from two
  // duplicate empty path nodes.
  final mergedNodes = <TreeNode<ActivatedRouteSnapshot>>{};
  for (final node in nodes) {
    if (!_hasEmptyPathConfig(node)) {
      result.add(node);
      continue;
    }
    TreeNode<ActivatedRouteSnapshot>? duplicateEmptyPathNode;
    for (final resultNode in result) {
      if (identical(node.value.routeConfig, resultNode.value.routeConfig)) {
        duplicateEmptyPathNode = resultNode;
        break;
      }
    }
    if (duplicateEmptyPathNode != null) {
      duplicateEmptyPathNode.children.addAll(node.children);
      mergedNodes.add(duplicateEmptyPathNode);
    } else {
      result.add(node);
    }
  }
  // For each node which has children from multiple sources, we need to
  // recompute a new `TreeNode` because duplicate empty path matches could
  // be at any level of the tree.
  for (final mergedNode in mergedNodes) {
    final mergedChildren = _mergeEmptyPathMatches(mergedNode.children);
    result.add(TreeNode<ActivatedRouteSnapshot>(mergedNode.value, mergedChildren));
  }
  final merged = [for (final n in result) if (!mergedNodes.contains(n)) n];
  _checkOutletNameUniqueness(merged);
  return merged;
}

void _checkOutletNameUniqueness(List<TreeNode<ActivatedRouteSnapshot>> nodes) {
  final names = <String, ActivatedRouteSnapshot>{};
  for (final n in nodes) {
    final routeWithSameOutletName = names[n.value.outlet];
    if (routeWithSameOutletName != null) {
      final p = routeWithSameOutletName.url.map((s) => s.toString()).join('/');
      final c = n.value.url.map((s) => s.toString()).join('/');
      throw RuntimeError(
          RouterErrorCode.twoSegmentsWithSameOutlet, "Two segments cannot have the same outlet name: '$p' and '$c'.");
    }
    names[n.value.outlet] = n.value;
  }
}

Data _getData(Route route) => route.data ?? const {};

ResolveData _getResolve(Route route) => route.resolve ?? const {};

/// Runs the recognizer (Angular's `recognize` / `new Recognizer(...)
/// .recognize()`) and returns the recognized state and the URL tree after
/// redirects.
///
/// Internal: exposed for the router's own tests only (not exported by
/// `package:ngx_next/router.dart`).
Future<({RouterStateSnapshot state, UrlTree tree})> debugRecognize(
  EnvironmentInjector injector,
  RouterConfigLoader configLoader,
  ComponentDef<Object?>? rootComponentType,
  Routes config,
  UrlTree urlTree,
  UrlSerializer urlSerializer,
  ParamsInheritanceStrategy paramsInheritanceStrategy, [
  AbortSignal? abortSignal,
]) async {
  final result = await _recognize(injector, configLoader, rootComponentType, config, urlTree, urlSerializer,
      paramsInheritanceStrategy, abortSignal ?? AbortController().signal);
  return (state: result.state, tree: result.tree);
}
