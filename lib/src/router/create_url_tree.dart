part of 'router_library.dart';

// Port of angular/packages/router/src/create_url_tree.ts.
//
// Commands are `List<Object?>`: path strings (`'/a'`, `'../b'`), other
// values used as segments (numbers...), `Map`s of matrix parameters, and
// `{'outlets': {name: commands}}` / `{'segmentPath': path}` maps.

/// Creates a [UrlTree] relative to an [ActivatedRouteSnapshot] (Angular's
/// `createUrlTreeFromSnapshot`).
UrlTree createUrlTreeFromSnapshot(ActivatedRouteSnapshot relativeTo, List<Object?> commands,
    [Params? queryParams, String? fragment, UrlSerializer urlSerializer = const DefaultUrlSerializer()]) {
  final relativeToUrlSegmentGroup = createSegmentGroupFromRoute(relativeTo);
  return createUrlTreeFromSegmentGroup(relativeToUrlSegmentGroup, commands, queryParams, fragment, urlSerializer);
}

UrlSegmentGroup createSegmentGroupFromRoute(ActivatedRouteSnapshot route) {
  UrlSegmentGroup? targetGroup;

  UrlSegmentGroup createSegmentGroupFromRouteRecursive(ActivatedRouteSnapshot currentRoute) {
    final childOutlets = <String, UrlSegmentGroup>{};
    for (final childSnapshot in currentRoute.children) {
      final root = createSegmentGroupFromRouteRecursive(childSnapshot);
      childOutlets[childSnapshot.outlet] = root;
    }
    final segmentGroup = UrlSegmentGroup(currentRoute.url, childOutlets);
    if (identical(currentRoute, route)) targetGroup = segmentGroup;
    return segmentGroup;
  }

  final rootCandidate = createSegmentGroupFromRouteRecursive(route.root);
  final rootSegmentGroup = createRoot(rootCandidate);
  return targetGroup ?? rootSegmentGroup;
}

UrlTree createUrlTreeFromSegmentGroup(UrlSegmentGroup relativeTo, List<Object?> commands, Params? queryParams,
    String? fragment, UrlSerializer urlSerializer) {
  var root = relativeTo;
  while (root.parent != null) {
    root = root.parent!;
  }
  // There are no commands so the `UrlTree` goes to the same path as the one
  // created from the `UrlSegmentGroup`. All we need to do is update the
  // `queryParams` and `fragment` without applying any other logic.
  if (commands.isEmpty) {
    return _tree(root, root, root, queryParams, fragment, urlSerializer);
  }
  final nav = _computeNavigation(commands);
  if (nav.toRoot()) {
    return _tree(root, root, UrlSegmentGroup([], {}), queryParams, fragment, urlSerializer);
  }
  final position = _findStartingPositionForTargetGroup(nav, root, relativeTo);
  final newSegmentGroup = position.processChildren
      ? _updateSegmentGroupChildren(position.segmentGroup, position.index, nav.commands)
      : _updateSegmentGroup(position.segmentGroup, position.index, nav.commands);
  return _tree(root, position.segmentGroup, newSegmentGroup, queryParams, fragment, urlSerializer);
}

bool _isMatrixParams(Object? command) =>
    command is Map && !truthy(command['outlets']) && !truthy(command['segmentPath']);

/// Determines if a given command has an `outlets` map. When we encounter a
/// command with an outlets k/v map, we need to apply each outlet
/// individually to the existing segment.
bool _isCommandWithOutlets(Object? command) => command is Map && truthy(command['outlets']);

Map<Object?, Object?> _outletsOf(Object? command) => (command as Map)['outlets'] as Map<Object?, Object?>;

/// Normalizes a query parameter by round-tripping it through the
/// serializer (Angular's `normalizeQueryParams` in create_url_tree.ts).
Object? _normalizeQueryParam(String k, Object? v, UrlSerializer urlSerializer) {
  // Empty keys are dropped by the parser, so a placeholder key is used for
  // the round trip (as upstream does).
  final key = k.isEmpty ? 'ɵ' : k;
  final tree = UrlTree()..queryParams = {key: v};
  return urlSerializer.parse(urlSerializer.serialize(tree)).queryParams[key];
}

UrlTree _tree(UrlSegmentGroup oldRoot, UrlSegmentGroup oldSegmentGroup, UrlSegmentGroup newSegmentGroup,
    Params? queryParams, String? fragment, UrlSerializer urlSerializer) {
  final qp = <String, Object?>{};
  queryParams?.forEach((key, value) {
    // This retains old behavior where each item in the array was converted
    // to a string.
    if (value == null) return;
    qp[key] = value is List
        ? [for (final v in value) _normalizeQueryParam(key, v, urlSerializer)]
        : _normalizeQueryParam(key, value, urlSerializer);
  });
  final UrlSegmentGroup rootCandidate;
  if (identical(oldRoot, oldSegmentGroup)) {
    rootCandidate = newSegmentGroup;
  } else {
    rootCandidate = _replaceSegment(oldRoot, oldSegmentGroup, newSegmentGroup);
  }
  final newRoot = createRoot(squashSegmentGroup(rootCandidate));
  return UrlTree(newRoot, qp, fragment);
}

/// Replaces the [oldSegment] which is located in some child of the
/// [current] with the [newSegment]. This also has the effect of creating
/// new `UrlSegmentGroup` copies to update references.
UrlSegmentGroup _replaceSegment(UrlSegmentGroup current, UrlSegmentGroup oldSegment, UrlSegmentGroup newSegment) {
  final children = <String, UrlSegmentGroup>{};
  current.children.forEach((outletName, c) {
    if (identical(c, oldSegment)) {
      children[outletName] = newSegment;
    } else {
      children[outletName] = _replaceSegment(c, oldSegment, newSegment);
    }
  });
  return UrlSegmentGroup(current.segments, children);
}

class _Navigation {
  _Navigation(this.isAbsolute, this.numberOfDoubleDots, this.commands) {
    if (isAbsolute && commands.isNotEmpty && _isMatrixParams(commands[0])) {
      throw RuntimeError(RouterErrorCode.rootSegmentMatrixParams, 'Root segment cannot have matrix parameters');
    }
    final cmdWithOutletIndex = commands.indexWhere(_isCommandWithOutlets);
    if (cmdWithOutletIndex != -1 && cmdWithOutletIndex != commands.length - 1) {
      throw RuntimeError(RouterErrorCode.misplacedOutletsCommand, '{outlets:{}} has to be the last command');
    }
  }

  final bool isAbsolute;
  final int numberOfDoubleDots;
  final List<Object?> commands;

  bool toRoot() => isAbsolute && commands.length == 1 && commands[0] == '/';
}

/// Transforms commands to a normalized `Navigation`.
_Navigation _computeNavigation(List<Object?> commands) {
  if (commands[0] is String && commands.length == 1 && commands[0] == '/') {
    return _Navigation(true, 0, commands);
  }
  var numberOfDoubleDots = 0;
  var isAbsolute = false;
  final res = <Object?>[];
  for (var cmdIdx = 0; cmdIdx < commands.length; cmdIdx++) {
    final cmd = commands[cmdIdx];
    if (cmd is Map) {
      if (truthy(cmd['outlets'])) {
        final outlets = <String, Object?>{};
        (cmd['outlets'] as Map<Object?, Object?>).forEach((name, commands) {
          outlets[name as String] = commands is String ? commands.split('/') : commands;
        });
        res.add({'outlets': outlets});
        continue;
      }
      if (truthy(cmd['segmentPath'])) {
        res.add(cmd['segmentPath']);
        continue;
      }
    }
    if (cmd is! String) {
      res.add(cmd);
      continue;
    }
    if (cmdIdx == 0) {
      final parts = cmd.split('/');
      for (var partIndex = 0; partIndex < parts.length; partIndex++) {
        final urlPart = parts[partIndex];
        if (partIndex == 0 && urlPart == '.') {
          // Skip './a'.
        } else if (partIndex == 0 && urlPart.isEmpty) {
          // '/a'
          isAbsolute = true;
        } else if (urlPart == '..') {
          // '../a'
          numberOfDoubleDots++;
        } else if (urlPart.isNotEmpty) {
          res.add(urlPart);
        }
      }
      continue;
    }
    res.add(cmd);
  }
  return _Navigation(isAbsolute, numberOfDoubleDots, res);
}

class _Position {
  _Position(this.segmentGroup, this.processChildren, this.index);
  final UrlSegmentGroup segmentGroup;
  final bool processChildren;
  final int index;
}

_Position _findStartingPositionForTargetGroup(_Navigation nav, UrlSegmentGroup root, UrlSegmentGroup target) {
  if (nav.isAbsolute) return _Position(root, true, 0);
  if (target.parent == null) return _Position(target, true, 0);
  // `nav.commands[0]` is `undefined` in JS for commands like `['../']`.
  final modifier = nav.commands.isNotEmpty && _isMatrixParams(nav.commands[0]) ? 0 : 1;
  final index = target.segments.length - 1 + modifier;
  return _createPositionApplyingDoubleDots(target, index, nav.numberOfDoubleDots);
}

_Position _createPositionApplyingDoubleDots(UrlSegmentGroup group, int index, int numberOfDoubleDots) {
  var g = group;
  var ci = index;
  var dd = numberOfDoubleDots;
  while (dd > ci) {
    dd -= ci;
    final parent = g.parent;
    if (parent == null) {
      throw RuntimeError(RouterErrorCode.invalidDoubleDots, "Invalid number of '../'");
    }
    g = parent;
    ci = g.segments.length;
  }
  return _Position(g, false, ci - dd);
}

Map<Object?, Object?> _getOutlets(List<Object?> commands) {
  if (_isCommandWithOutlets(commands[0])) return _outletsOf(commands[0]);
  return {PRIMARY_OUTLET: commands};
}

UrlSegmentGroup _updateSegmentGroup(UrlSegmentGroup? segmentGroup, int startIndex, List<Object?> commands) {
  segmentGroup ??= UrlSegmentGroup([], {});
  if (segmentGroup.segments.isEmpty && segmentGroup.hasChildren()) {
    return _updateSegmentGroupChildren(segmentGroup, startIndex, commands);
  }
  final m = _prefixedWith(segmentGroup, startIndex, commands);
  final slicedCommands = commands.sublist(m.commandIndex);
  if (m.match && m.pathIndex < segmentGroup.segments.length) {
    final g = UrlSegmentGroup(segmentGroup.segments.sublist(0, m.pathIndex), {});
    g.children[PRIMARY_OUTLET] =
        UrlSegmentGroup(segmentGroup.segments.sublist(m.pathIndex), segmentGroup.children);
    return _updateSegmentGroupChildren(g, 0, slicedCommands);
  } else if (m.match && slicedCommands.isEmpty) {
    return UrlSegmentGroup(segmentGroup.segments, {});
  } else if (m.match && !segmentGroup.hasChildren()) {
    return _createNewSegmentGroup(segmentGroup, startIndex, commands);
  } else if (m.match) {
    return _updateSegmentGroupChildren(segmentGroup, 0, slicedCommands);
  } else {
    return _createNewSegmentGroup(segmentGroup, startIndex, commands);
  }
}

UrlSegmentGroup _updateSegmentGroupChildren(UrlSegmentGroup segmentGroup, int startIndex, List<Object?> commands) {
  if (commands.isEmpty) return UrlSegmentGroup(segmentGroup.segments, {});
  final outlets = _getOutlets(commands);
  final children = <String, UrlSegmentGroup>{};
  // If the set of commands applies to anything other than the primary
  // outlet and the child segment is an empty path primary segment on its
  // own, we want to apply the commands to the empty child path rather than
  // here. The outcome is that the empty primary child is effectively
  // removed from the final output UrlTree.
  final primaryChild = segmentGroup.children[PRIMARY_OUTLET];
  if (outlets.keys.any((o) => o != PRIMARY_OUTLET) &&
      primaryChild != null &&
      segmentGroup.numberOfChildren == 1 &&
      primaryChild.segments.isEmpty) {
    final childrenOfEmptyChild = _updateSegmentGroupChildren(primaryChild, startIndex, commands);
    return UrlSegmentGroup(segmentGroup.segments, childrenOfEmptyChild.children);
  }
  outlets.forEach((outlet, outletCommands) {
    var cmds = outletCommands;
    if (cmds is String) cmds = <Object?>[cmds];
    if (cmds != null) {
      children[outlet as String] =
          _updateSegmentGroup(segmentGroup.children[outlet], startIndex, cmds as List<Object?>);
    }
  });
  segmentGroup.children.forEach((childOutlet, child) {
    if (!outlets.containsKey(childOutlet)) children[childOutlet] = child;
  });
  return UrlSegmentGroup(segmentGroup.segments, children);
}

class _PrefixMatch {
  const _PrefixMatch(this.match, this.pathIndex, this.commandIndex);
  final bool match;
  final int pathIndex;
  final int commandIndex;
}

const _PrefixMatch _noPrefixMatch = _PrefixMatch(false, 0, 0);

_PrefixMatch _prefixedWith(UrlSegmentGroup segmentGroup, int startIndex, List<Object?> commands) {
  var currentCommandIndex = 0;
  var currentPathIndex = startIndex;
  while (currentPathIndex < segmentGroup.segments.length) {
    if (currentCommandIndex >= commands.length) return _noPrefixMatch;
    final path = segmentGroup.segments[currentPathIndex];
    final command = commands[currentCommandIndex];
    // Do not try to consume command as part of the prefixing if it has
    // outlets because it can contain things like `[{outlets: ...}]`.
    if (_isCommandWithOutlets(command)) break;
    final curr = jsString(command);
    final next = currentCommandIndex < commands.length - 1 ? commands[currentCommandIndex + 1] : null;
    if (curr.isNotEmpty && next is Map && next['outlets'] == null) {
      if (!_compare(curr, next, path)) return _noPrefixMatch;
      currentCommandIndex += 2;
    } else {
      if (!_compare(curr, const {}, path)) return _noPrefixMatch;
      currentCommandIndex++;
    }
    currentPathIndex++;
  }
  return _PrefixMatch(true, currentPathIndex, currentCommandIndex);
}

UrlSegmentGroup _createNewSegmentGroup(UrlSegmentGroup segmentGroup, int startIndex, List<Object?> commands) {
  final paths = segmentGroup.segments.sublist(0, startIndex);
  var i = 0;
  while (i < commands.length) {
    final command = commands[i];
    if (_isCommandWithOutlets(command)) {
      final children = _createNewSegmentChildren(_outletsOf(command));
      return UrlSegmentGroup(paths, children);
    }
    // If we start with an object literal, we need to reuse the path part
    // from the segment.
    if (i == 0 && _isMatrixParams(commands[0])) {
      final p = segmentGroup.segments[startIndex];
      paths.add(UrlSegment(p.path, _stringify(commands[0] as Map<Object?, Object?>)));
      i++;
      continue;
    }
    final curr = jsString(command);
    final next = i < commands.length - 1 ? commands[i + 1] : null;
    if (curr.isNotEmpty && next != null && _isMatrixParams(next)) {
      paths.add(UrlSegment(curr, _stringify(next as Map<Object?, Object?>)));
      i += 2;
    } else {
      paths.add(UrlSegment(curr, {}));
      i++;
    }
  }
  return UrlSegmentGroup(paths, {});
}

Map<String, UrlSegmentGroup> _createNewSegmentChildren(Map<Object?, Object?> outlets) {
  final children = <String, UrlSegmentGroup>{};
  outlets.forEach((outlet, commands) {
    var cmds = commands;
    if (cmds is String) cmds = <Object?>[cmds];
    if (cmds != null) {
      children[outlet as String] = _createNewSegmentGroup(UrlSegmentGroup([], {}), 0, cmds as List<Object?>);
    }
  });
  return children;
}

Map<String, String> _stringify(Map<Object?, Object?> params) => {
      for (final e in params.entries) jsString(e.key): jsString(e.value),
    };

bool _compare(String path, Map<Object?, Object?> params, UrlSegment segment) =>
    path == segment.path && shallowEqual(params, segment.parameters);
