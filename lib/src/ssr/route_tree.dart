// Port of the route tree of @angular/ssr
// (angular-cli/packages/angular/ssr/src/routes/route-tree.ts, 22.3.0).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import 'route_config.dart';
import 'url.dart';

/// What the tree knows of a route.
class RouteTreeNodeMetadata {
  RouteTreeNodeMetadata({
    required this.route,
    required this.renderMode,
    this.redirectTo,
    this.relativeRedirect,
    this.status,
    this.headers,
    this.preload,
    this.fallback,
    this.getPrerenderParams,
    this.presentInClientRouter = false,
  });

  /// The route, with a leading slash and `*` for its parameters.
  String route;
  RenderMode renderMode;
  String? redirectTo;
  bool? relativeRedirect;
  int? status;
  Map<String, String>? headers;

  /// The modules the page of the route preloads (`modulepreload`).
  List<String>? preload;

  // The additional metadata of the server configuration tree.
  PrerenderFallback? fallback;
  Future<List<Map<String, String>>> Function()? getPrerenderParams;
  bool presentInClientRouter;

  RouteTreeNodeMetadata copyWith({String? route, RenderMode? renderMode, String? redirectTo, bool clearRedirect = false}) =>
      RouteTreeNodeMetadata(
        route: route ?? this.route,
        renderMode: renderMode ?? this.renderMode,
        redirectTo: clearRedirect ? null : redirectTo ?? this.redirectTo,
        relativeRedirect: relativeRedirect,
        status: status,
        headers: headers,
        preload: preload,
        fallback: fallback,
        getPrerenderParams: getPrerenderParams,
        presentInClientRouter: presentInClientRouter,
      );

  /// The serializable form (`SerializableRouteTreeNode` items).
  Map<String, Object?> toJson() => {
        if (redirectTo != null) 'redirectTo': redirectTo,
        if (relativeRedirect != null) 'relativeRedirect': relativeRedirect,
        'route': route,
        if (status != null) 'status': status,
        if (headers != null) 'headers': headers,
        'renderMode': renderMode.index,
        if (preload != null) 'preload': preload,
      };

  static RouteTreeNodeMetadata fromJson(Map<String, Object?> json) => RouteTreeNodeMetadata(
        route: json['route']! as String,
        renderMode: RenderMode.values[json['renderMode'] as int? ?? RenderMode.prerender.index],
        redirectTo: json['redirectTo'] as String?,
        relativeRedirect: json['relativeRedirect'] as bool?,
        status: json['status'] as int?,
        headers: (json['headers'] as Map?)?.cast<String, String>(),
        preload: (json['preload'] as List?)?.cast<String>(),
      );
}

class _Node {
  final Map<String, _Node> children = {};
  RouteTreeNodeMetadata? metadata;
}

/// The routes of an application, by their segments: `*` for a parameter
/// (`:id`), `**` for the rest of the path.
class RouteTree {
  final _Node _root = _Node();

  /// Inserts [metadata] for [route] (its `route` is set to the normalized
  /// route).
  void insert(String route, RouteTreeNodeMetadata metadata) {
    var node = _root;
    final normalized = <String>[];
    for (final segment in _segments(route)) {
      final s = segment.startsWith(':') ? '*' : segment;
      node = node.children.putIfAbsent(s, _Node.new);
      normalized.add(s);
    }
    node.metadata = metadata.copyWith(route: addLeadingSlash(normalized.join('/')));
  }

  /// The metadata of the route that matches [route]: exact segments first,
  /// then `*`, then `**`.
  RouteTreeNodeMetadata? match(String route) => _traverseBySegments(_segments(route), _root, 0)?.metadata;

  /// The metadata of all the routes, depth first.
  Iterable<RouteTreeNodeMetadata> traverse([_Node? node]) sync* {
    node ??= _root;
    if (node.metadata case final m?) yield m;
    for (final child in node.children.values) {
      yield* traverse(child);
    }
  }

  List<Map<String, Object?>> toObject() => [for (final m in traverse()) m.toJson()];

  static RouteTree fromObject(List<Map<String, Object?>> value) {
    final tree = RouteTree();
    for (final item in value) {
      final m = RouteTreeNodeMetadata.fromJson(item);
      tree.insert(m.route, m);
    }
    return tree;
  }

  static List<String> _segments(String route) =>
      [for (final s in route.split('/')) if (s.isNotEmpty) decodeUriComponent(s)];

  _Node? _traverseBySegments(List<String> segments, _Node node, int index) {
    if (index >= segments.length) return node.metadata != null ? node : node.children['**'];
    if (node.children.isEmpty) return null;
    final segment = segments[index];
    if (node.children[segment] case final exact?) {
      if (_traverseBySegments(segments, exact, index + 1) case final match?) return match;
    }
    if (node.children['*'] case final wildcard?) {
      if (_traverseBySegments(segments, wildcard, index + 1) case final match?) return match;
    }
    return node.children['**'];
  }
}
