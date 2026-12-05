part of 'router_library.dart';

// Port of angular/packages/router/src/url_tree.ts.

/// How a parameter set is compared by [containsTree]/[isActive].
enum ParamMatchOption { exact, subset, ignored }

/// How paths are compared by [containsTree]/[isActive].
enum PathMatchOption { exact, subset }

/// How fragments are compared by [containsTree]/[isActive].
enum FragmentMatchOption { exact, ignored }

/// Options to configure how to determine if a router link is active
/// (Angular's `IsActiveMatchOptions`).
class IsActiveMatchOptions {
  const IsActiveMatchOptions({
    required this.matrixParams,
    required this.queryParams,
    required this.paths,
    required this.fragment,
  });

  final ParamMatchOption matrixParams;
  final ParamMatchOption queryParams;
  final PathMatchOption paths;
  final FragmentMatchOption fragment;

  /// Overrides some options (Angular's `{...options, ...partial}`).
  IsActiveMatchOptions copyWith({
    ParamMatchOption? matrixParams,
    ParamMatchOption? queryParams,
    PathMatchOption? paths,
    FragmentMatchOption? fragment,
  }) =>
      IsActiveMatchOptions(
        matrixParams: matrixParams ?? this.matrixParams,
        queryParams: queryParams ?? this.queryParams,
        paths: paths ?? this.paths,
        fragment: fragment ?? this.fragment,
      );

  @override
  bool operator ==(Object other) =>
      other is IsActiveMatchOptions &&
      other.matrixParams == matrixParams &&
      other.queryParams == queryParams &&
      other.paths == paths &&
      other.fragment == fragment;

  @override
  int get hashCode => Object.hash(matrixParams, queryParams, paths, fragment);
}

/// The equivalent of `routerLinkActiveOptions: {exact: true}`.
const IsActiveMatchOptions exactMatchOptions = IsActiveMatchOptions(
  paths: PathMatchOption.exact,
  fragment: FragmentMatchOption.ignored,
  matrixParams: ParamMatchOption.ignored,
  queryParams: ParamMatchOption.exact,
);

/// The equivalent of `routerLinkActiveOptions: {exact: false}`.
const IsActiveMatchOptions subsetMatchOptions = IsActiveMatchOptions(
  paths: PathMatchOption.subset,
  fragment: FragmentMatchOption.ignored,
  matrixParams: ParamMatchOption.ignored,
  queryParams: ParamMatchOption.subset,
);

/// Returns a computed signal of whether the given url is activated in the
/// [router] (Angular's `isActive`). [url] is a `String` or a [UrlTree].
Signal<bool> isActive(Object url, Router router, [IsActiveMatchOptions? matchOptions]) {
  final urlTree = url is UrlTree ? url : router.parseUrl(url as String);
  return computed(() => containsTree(
        router.lastSuccessfulNavigation()?.finalUrl ?? UrlTree(),
        urlTree,
        matchOptions,
      ));
}

/// Whether [containee] is contained in [container] according to [options]
/// (defaults: [subsetMatchOptions]).
bool containsTree(UrlTree container, UrlTree containee, [IsActiveMatchOptions? options]) {
  final o = options ?? subsetMatchOptions;
  return _comparePaths(o.paths, container.root, containee.root, o.matrixParams) &&
      _compareParams(o.queryParams, container.queryParams, containee.queryParams) &&
      !(o.fragment == FragmentMatchOption.exact && container.fragment != containee.fragment);
}

bool _comparePaths(
        PathMatchOption option, UrlSegmentGroup container, UrlSegmentGroup containee, ParamMatchOption matrix) =>
    switch (option) {
      PathMatchOption.exact => _equalSegmentGroups(container, containee, matrix),
      PathMatchOption.subset => _containsSegmentGroup(container, containee, matrix),
    };

bool _compareParams(ParamMatchOption option, Map<String, Object?> container, Map<String, Object?> containee) =>
    switch (option) {
      ParamMatchOption.exact => _equalParams(container, containee),
      ParamMatchOption.subset => _containsParams(container, containee),
      ParamMatchOption.ignored => true,
    };

bool _equalParams(Map<String, Object?> container, Map<String, Object?> containee) {
  // TODO(router): upstream does not handle array params correctly either.
  return shallowEqual(container, containee);
}

bool _equalSegmentGroups(UrlSegmentGroup container, UrlSegmentGroup containee, ParamMatchOption matrixParams) {
  if (!equalPath(container.segments, containee.segments)) return false;
  if (!_matrixParamsMatch(container.segments, containee.segments, matrixParams)) return false;
  if (container.numberOfChildren != containee.numberOfChildren) return false;
  for (final c in containee.children.keys) {
    final cc = container.children[c];
    if (cc == null) return false;
    if (!_equalSegmentGroups(cc, containee.children[c]!, matrixParams)) return false;
  }
  return true;
}

bool _containsParams(Map<String, Object?> container, Map<String, Object?> containee) {
  if (containee.length > container.length) return false;
  for (final key in containee.keys) {
    if (!equalArraysOrString(container[key], containee[key])) return false;
  }
  return true;
}

bool _containsSegmentGroup(UrlSegmentGroup container, UrlSegmentGroup containee, ParamMatchOption matrixParams) =>
    _containsSegmentGroupHelper(container, containee, containee.segments, matrixParams);

bool _containsSegmentGroupHelper(UrlSegmentGroup container, UrlSegmentGroup containee,
    List<UrlSegment> containeePaths, ParamMatchOption matrixParams) {
  if (container.segments.length > containeePaths.length) {
    final current = container.segments.sublist(0, containeePaths.length);
    if (!equalPath(current, containeePaths)) return false;
    if (containee.hasChildren()) return false;
    if (!_matrixParamsMatch(current, containeePaths, matrixParams)) return false;
    return true;
  } else if (container.segments.length == containeePaths.length) {
    if (!equalPath(container.segments, containeePaths)) return false;
    if (!_matrixParamsMatch(container.segments, containeePaths, matrixParams)) return false;
    for (final c in containee.children.keys) {
      final cc = container.children[c];
      if (cc == null) return false;
      if (!_containsSegmentGroup(cc, containee.children[c]!, matrixParams)) return false;
    }
    return true;
  } else {
    final current = containeePaths.sublist(0, container.segments.length);
    final next = containeePaths.sublist(container.segments.length);
    if (!equalPath(container.segments, current)) return false;
    if (!_matrixParamsMatch(container.segments, current, matrixParams)) return false;
    final primary = container.children[PRIMARY_OUTLET];
    if (primary == null) return false;
    return _containsSegmentGroupHelper(primary, containee, next, matrixParams);
  }
}

bool _matrixParamsMatch(List<UrlSegment> containerPaths, List<UrlSegment> containeePaths, ParamMatchOption options) {
  for (var i = 0; i < containeePaths.length; i++) {
    if (!_compareParams(options, containerPaths[i].parameters, containeePaths[i].parameters)) return false;
  }
  return true;
}

/// Represents the parsed URL (Angular's `UrlTree`).
///
/// Since a router state is a tree, and the URL is nothing but a serialized
/// state, the URL is a serialized tree.
class UrlTree {
  UrlTree([UrlSegmentGroup? root, Params? queryParams, this.fragment])
      : root = root ?? UrlSegmentGroup([], {}),
        queryParams = queryParams ?? {} {
    if (this.root.segments.isNotEmpty) {
      throw RuntimeError(
          RouterErrorCode.invalidRootUrlSegment,
          'The root `UrlSegmentGroup` should not contain `segments`. '
          'Instead, these segments belong in the `children` so they can be associated with a named outlet.');
    }
  }

  /// The root segment group of the URL tree.
  final UrlSegmentGroup root;

  /// The query params of the URL.
  Params queryParams;

  /// The fragment of the URL.
  String? fragment;

  ParamMap? _queryParamMap;

  ParamMap get queryParamMap => _queryParamMap ??= convertToParamMap(queryParams);

  /// Serializes with the default serializer.
  @override
  String toString() => _defaultSerializer.serialize(this);
}

/// A node in a [UrlTree] (Angular's `UrlSegmentGroup`).
class UrlSegmentGroup {
  UrlSegmentGroup(this.segments, this.children) {
    for (final v in children.values) {
      v.parent = this;
    }
  }

  /// The URL segments of this group.
  final List<UrlSegment> segments;

  /// The list of children of this group, by outlet.
  Map<String, UrlSegmentGroup> children;

  /// The parent node in the URL tree.
  UrlSegmentGroup? parent;

  bool hasChildren() => numberOfChildren > 0;

  int get numberOfChildren => children.length;

  @override
  String toString() => serializePaths(this);
}

/// A single URL segment with its matrix parameters (Angular's
/// `UrlSegment`). For `/team;id=33` the path is `team` and the parameters
/// are `{id: '33'}`.
class UrlSegment {
  UrlSegment(this.path, this.parameters);

  /// The path part of a URL segment.
  String path;

  /// The matrix parameters associated with a segment.
  Map<String, String> parameters;

  ParamMap? _parameterMap;

  ParamMap get parameterMap => _parameterMap ??= convertToParamMap(parameters);

  @override
  String toString() => serializePath(this);
}

bool equalSegments(List<UrlSegment> as, List<UrlSegment> bs) {
  if (!equalPath(as, bs)) return false;
  for (var i = 0; i < as.length; i++) {
    if (!shallowEqual(as[i].parameters, bs[i].parameters)) return false;
  }
  return true;
}

bool equalPath(List<UrlSegment> as, List<UrlSegment> bs) {
  if (as.length != bs.length) return false;
  for (var i = 0; i < as.length; i++) {
    if (as[i].path != bs[i].path) return false;
  }
  return true;
}

List<T> mapChildrenIntoArray<T>(UrlSegmentGroup segment, List<T> Function(UrlSegmentGroup v, String k) fn) {
  final res = <T>[];
  segment.children.forEach((childOutlet, child) {
    if (childOutlet == PRIMARY_OUTLET) res.addAll(fn(child, childOutlet));
  });
  segment.children.forEach((childOutlet, child) {
    if (childOutlet != PRIMARY_OUTLET) res.addAll(fn(child, childOutlet));
  });
  return res;
}

/// Serializes and deserializes a URL string into a URL tree (Angular's
/// `UrlSerializer`). Defaults to [DefaultUrlSerializer].
abstract class UrlSerializer {
  const UrlSerializer();

  /// Parse a url into a [UrlTree].
  UrlTree parse(String url);

  /// Converts a [UrlTree] into a url.
  String serialize(UrlTree tree);
}

/// The default URL serializer: `/inbox/33(popup:compose)`,
/// `/inbox/33;open=true/messages/44`.
class DefaultUrlSerializer implements UrlSerializer {
  const DefaultUrlSerializer();

  @override
  UrlTree parse(String url) {
    final p = _UrlParser(url);
    return UrlTree(p.parseRootSegment(), p.parseQueryParams(), p.parseFragment());
  }

  @override
  String serialize(UrlTree tree) {
    var segment = '/${_serializeSegment(tree.root, true)}';
    if (_isProtocolRelative(segment)) {
      // ignore: avoid_print
      print(formatRuntimeError(RouterErrorCode.protocolRelativeUrlNotAllowed,
          "Cannot serialize a UrlTree that would produce a protocol-relative URL. Falling back to '/' instead."));
      segment = '/';
    }
    final query = _serializeQueryParams(tree.queryParams);
    final fragment = tree.fragment != null ? '#${encodeUriFragment(tree.fragment!)}' : '';
    return '$segment$query$fragment';
  }
}

final UrlParts _dummyBase = parseUrlParts('http://fake');

bool _isProtocolRelative(String url) {
  // Equivalent of `new URL(url, 'http://fake')` checks.
  final resolved = parseUrlParts(url, base: _dummyBase);
  return resolved.origin != _dummyBase.origin || resolved.pathname.startsWith('//');
}

const DefaultUrlSerializer _defaultSerializer = DefaultUrlSerializer();

String serializePaths(UrlSegmentGroup segment) => segment.segments.map(serializePath).join('/');

String _serializeSegment(UrlSegmentGroup segment, bool root) {
  if (!segment.hasChildren()) return serializePaths(segment);
  if (root) {
    final primaryChild = segment.children[PRIMARY_OUTLET];
    final primary = primaryChild != null ? _serializeSegment(primaryChild, false) : '';
    final children = <String>[];
    segment.children.forEach((k, v) {
      if (k != PRIMARY_OUTLET) children.add('$k:${_serializeSegment(v, false)}');
    });
    return children.isNotEmpty ? '$primary(${children.join('//')})' : primary;
  } else {
    // Use no parenthesis if the only child is a primary outlet route.
    final primaryChild = segment.children[PRIMARY_OUTLET];
    if (segment.children.length == 1 && primaryChild != null) {
      return '${serializePaths(segment)}/${_serializeSegment(primaryChild, false)}';
    }
    final children = mapChildrenIntoArray<String>(segment, (v, k) {
      if (k == PRIMARY_OUTLET) {
        return [_escapeOutletDelimiter(_serializeSegment(segment.children[PRIMARY_OUTLET]!, false))];
      }
      return ['$k:${_serializeSegment(v, false)}'];
    });
    return '${serializePaths(segment)}/(${children.join('//')})';
  }
}

String _escapeOutletDelimiter(String serializedPrimary) =>
    serializedPrimary.replaceFirstMapped(_segmentRe, (m) => m[0]!.replaceAll(':', '%3A'));

final RegExp _pct40 = RegExp('%40');
final RegExp _pct3A = RegExp('%3A', caseSensitive: false);
final RegExp _pct24 = RegExp('%24');
final RegExp _pct2C = RegExp('%2C', caseSensitive: false);
final RegExp _pct3B = RegExp('%3B', caseSensitive: false);
final RegExp _pct26 = RegExp('%26', caseSensitive: false);

/// `encodeURIComponent` keeping `@ : $ ,` readable (Angular's
/// `encodeUriString`).
String _encodeUriString(String s) => Uri.encodeComponent(s)
    .replaceAll(_pct40, '@')
    .replaceAll(_pct3A, ':')
    .replaceAll(_pct24, r'$')
    .replaceAll(_pct2C, ',');

/// Encodes a query key/value: like [_encodeUriString] plus a readable `;`.
String encodeUriQuery(String s) => _encodeUriString(s).replaceAll(_pct3B, ';');

/// Encodes the fragment with `encodeURI`.
String encodeUriFragment(String s) => Uri.encodeFull(s);

/// Encodes a path segment or matrix param: like [_encodeUriString] with
/// `(`/`)` escaped and `&` readable.
String encodeUriSegment(String s) =>
    _encodeUriString(s).replaceAll('(', '%28').replaceAll(')', '%29').replaceAll(_pct26, '&');

/// `decodeURIComponent`.
String decode(String s) => _decodeUriComponent(s);

/// Query keys/values: `+` is a space.
String decodeQuery(String s) => decode(s.replaceAll('+', '%20'));

String _decodeUriComponent(String s) {
  if (!s.contains('%')) return s;
  try {
    return Uri.decodeComponent(s);
  } on ArgumentError catch (e) {
    throw FormatException('URIError: URI malformed ($e)', s);
  }
}

String serializePath(UrlSegment path) => '${encodeUriSegment(path.path)}${_serializeMatrixParams(path.parameters)}';

String _serializeMatrixParams(Map<String, String> params) {
  if (params.isEmpty) return '';
  final sb = StringBuffer();
  params.forEach((key, value) {
    sb
      ..write(';')
      ..write(encodeUriSegment(key))
      ..write('=')
      ..write(encodeUriSegment(value));
  });
  return sb.toString();
}

String _serializeQueryParams(Map<String, Object?> params) {
  final strParams = <String>[];
  params.forEach((name, value) {
    final String s;
    if (value is List) {
      s = value.map((v) => '${encodeUriQuery(name)}=${encodeUriQuery(jsString(v))}').join('&');
    } else {
      s = '${encodeUriQuery(name)}=${encodeUriQuery(jsString(value))}';
    }
    if (s.isNotEmpty) strParams.add(s);
  });
  return strParams.isNotEmpty ? '?${strParams.join('&')}' : '';
}

final RegExp _segmentRe = RegExp(r'^[^\/()?;#]+');

String _matchSegments(String str) => _segmentRe.firstMatch(str)?[0] ?? '';

final RegExp _matrixParamSegmentRe = RegExp(r'^[^\/()?;=#]+');

String _matchMatrixKeySegments(String str) => _matrixParamSegmentRe.firstMatch(str)?[0] ?? '';

final RegExp _queryParamRe = RegExp(r'^[^=?&#]+');

String _matchQueryParams(String str) => _queryParamRe.firstMatch(str)?[0] ?? '';

final RegExp _queryParamValueRe = RegExp(r'^[^&#]+');

String _matchUrlQueryParamValue(String str) => _queryParamValueRe.firstMatch(str)?[0] ?? '';

class _UrlParser {
  _UrlParser(this.url) : _remaining = url;

  final String url;
  String _remaining;

  UrlSegmentGroup parseRootSegment() {
    // Consume all leading slashes: `///path` would otherwise serialize to a
    // protocol-relative `//path`.
    while (_consumeOptional('/')) {}
    if (_remaining.isEmpty || _peekStartsWith('?') || _peekStartsWith('#')) {
      return UrlSegmentGroup([], {});
    }
    // The root segment group never has segments.
    return UrlSegmentGroup([], _parseChildren());
  }

  Params parseQueryParams() {
    final params = <String, Object?>{};
    if (_consumeOptional('?')) {
      do {
        _parseQueryParam(params);
      } while (_consumeOptional('&'));
    }
    return params;
  }

  String? parseFragment() => _consumeOptional('#') ? _decodeUriComponent(_remaining) : null;

  Map<String, UrlSegmentGroup> _parseChildren([int depth = 0]) {
    if (depth > 50) {
      throw RuntimeError(RouterErrorCode.unparsableUrl, 'URL is too deep');
    }
    if (_remaining.isEmpty) return {};
    _consumeOptional('/');
    final segments = <UrlSegment>[];
    if (!_peekStartsWith('(')) segments.add(_parseSegment());
    while (_peekStartsWith('/') && !_peekStartsWith('//') && !_peekStartsWith('/(')) {
      _capture('/');
      segments.add(_parseSegment());
    }
    var children = <String, UrlSegmentGroup>{};
    if (_peekStartsWith('/(')) {
      _capture('/');
      children = _parseParens(true, depth);
    }
    var res = <String, UrlSegmentGroup>{};
    if (_peekStartsWith('(')) res = _parseParens(false, depth);
    if (segments.isNotEmpty || children.isNotEmpty) {
      res[PRIMARY_OUTLET] = UrlSegmentGroup(segments, children);
    }
    return res;
  }

  // Parse a segment with its matrix parameters, ie `name;k1=v1;k2`.
  UrlSegment _parseSegment() {
    final path = _matchSegments(_remaining);
    if (path.isEmpty && _peekStartsWith(';')) {
      throw RuntimeError(
          RouterErrorCode.emptyPathWithParams, "Empty path url segment cannot have parameters: '$_remaining'.");
    }
    _capture(path);
    return UrlSegment(decode(path), _parseMatrixParams());
  }

  Map<String, String> _parseMatrixParams() {
    final params = <String, String>{};
    while (_consumeOptional(';')) {
      _parseParam(params);
    }
    return params;
  }

  void _parseParam(Map<String, String> params) {
    final key = _matchMatrixKeySegments(_remaining);
    if (key.isEmpty) return;
    _capture(key);
    var value = '';
    if (_consumeOptional('=')) {
      final valueMatch = _matchSegments(_remaining);
      if (valueMatch.isNotEmpty) {
        value = valueMatch;
        _capture(value);
      }
    }
    params[decode(key)] = decode(value);
  }

  // Parse a single query parameter `name[=value]`.
  void _parseQueryParam(Params params) {
    final key = _matchQueryParams(_remaining);
    if (key.isEmpty) return;
    _capture(key);
    var value = '';
    if (_consumeOptional('=')) {
      final valueMatch = _matchUrlQueryParamValue(_remaining);
      if (valueMatch.isNotEmpty) {
        value = valueMatch;
        _capture(value);
      }
    }
    final decodedKey = decodeQuery(key);
    final decodedVal = decodeQuery(value);
    if (params.containsKey(decodedKey)) {
      // Append to existing values.
      var currentVal = params[decodedKey];
      if (currentVal is! List) {
        currentVal = <Object?>[currentVal];
        params[decodedKey] = currentVal;
      }
      currentVal.add(decodedVal);
    } else {
      // Create a new value.
      params[decodedKey] = decodedVal;
    }
  }

  // Parse `(a/b//outlet_name:c/d)`.
  Map<String, UrlSegmentGroup> _parseParens(bool allowPrimary, int depth) {
    final segments = <String, UrlSegmentGroup>{};
    _capture('(');
    while (!_consumeOptional(')') && _remaining.isNotEmpty) {
      final path = _matchSegments(_remaining);
      final next = path.length < _remaining.length ? _remaining[path.length] : null;
      // If is is not one of these characters, then the segment was unescaped
      // or the group was not closed.
      if (next != '/' && next != ')' && next != ';') {
        throw RuntimeError(RouterErrorCode.unparsableUrl, "Cannot parse url '$url'");
      }
      String? outletName;
      final colon = path.indexOf(':');
      if (colon > -1) {
        outletName = path.substring(0, colon);
        _capture(outletName);
        _capture(':');
      } else if (allowPrimary) {
        outletName = PRIMARY_OUTLET;
      }
      final children = _parseChildren(depth + 1);
      final primary = children[PRIMARY_OUTLET];
      final child = children.length == 1 && primary != null ? primary : UrlSegmentGroup([], children);
      segments[outletName ?? PRIMARY_OUTLET] = child;
      _consumeOptional('//');
    }
    return segments;
  }

  bool _peekStartsWith(String str) => _remaining.startsWith(str);

  // Consumes the prefix when it is present and returns whether it has been
  // consumed.
  bool _consumeOptional(String str) {
    if (_remaining.startsWith(str)) {
      _remaining = _remaining.substring(str.length);
      return true;
    }
    return false;
  }

  void _capture(String str) {
    if (!_consumeOptional(str)) {
      throw RuntimeError(RouterErrorCode.unexpectedValueInUrl, 'Expected "$str".');
    }
  }
}

UrlSegmentGroup createRoot(UrlSegmentGroup rootCandidate) => rootCandidate.segments.isNotEmpty
    ? UrlSegmentGroup([], {PRIMARY_OUTLET: rootCandidate})
    : rootCandidate;

/// Recursively merges primary segment children into their parents and also
/// drops empty children (those which have no segments and no children
/// themselves). This results in a URL tree that is easier to compare.
UrlSegmentGroup squashSegmentGroup(UrlSegmentGroup segmentGroup) {
  final newChildren = <String, UrlSegmentGroup>{};
  segmentGroup.children.forEach((childOutlet, child) {
    final childCandidate = squashSegmentGroup(child);
    // Moves named children in an empty path primary child into this group.
    if (childOutlet == PRIMARY_OUTLET && childCandidate.segments.isEmpty && childCandidate.hasChildren()) {
      childCandidate.children.forEach((grandChildOutlet, grandChild) {
        newChildren[grandChildOutlet] = grandChild;
      });
    } else if (childCandidate.segments.isNotEmpty || childCandidate.hasChildren()) {
      // Don't add empty children.
      newChildren[childOutlet] = childCandidate;
    }
  });
  final s = UrlSegmentGroup(segmentGroup.segments, newChildren);
  return _mergeTrivialChildren(s);
}

UrlSegmentGroup _mergeTrivialChildren(UrlSegmentGroup s) {
  final c = s.children[PRIMARY_OUTLET];
  if (s.numberOfChildren == 1 && c != null) {
    return UrlSegmentGroup([...s.segments, ...c.segments], c.children);
  }
  return s;
}

bool isUrlTree(Object? v) => v is UrlTree;
