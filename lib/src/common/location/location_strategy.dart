// Port of angular/packages/common/src/location/location_strategy.ts and
// hash_location_strategy.ts.
import '../../core/di/injector.dart';
import 'platform_location.dart';
import 'util.dart';

/// Enables the `Location` service to read route state from the browser's URL
/// (Angular's `LocationStrategy`). Defaults to [PathLocationStrategy].
abstract class LocationStrategy {
  const LocationStrategy();

  String path([bool includeHash = false]);
  String prepareExternalUrl(String internal);
  Object? getState();
  void pushState(Object? state, String title, String url, String queryParams);
  void replaceState(Object? state, String title, String url, String queryParams);
  void forward();
  void back();
  void historyGo(int relativePosition) {
    throw UnsupportedError('Not implemented');
  }

  void onPopState(LocationChangeListener fn);
  String getBaseHref();
}

/// The base href used by [PathLocationStrategy] and [HashLocationStrategy]
/// when provided (Angular's `APP_BASE_HREF`).
const InjectionToken<String> APP_BASE_HREF = InjectionToken<String>('appBaseHref');

/// Origin (`protocol//host[:port]`) of [location], or '' when unknown.
String _originOf(PlatformLocation location) {
  final host = location.hostname;
  if (host.isEmpty) return '';
  final port = location.port;
  return '${location.protocol}//$host${port.isEmpty ? '' : ':$port'}';
}

/// A [LocationStrategy] that represents its state in the path of the
/// browser's URL (Angular's `PathLocationStrategy`).
class PathLocationStrategy extends LocationStrategy implements OnDestroy {
  /// Creates the strategy. When [href] is null, the base href comes from the
  /// document's `<base>` element, then from the location's origin.
  PathLocationStrategy(this._platformLocation, [String? href])
      : _baseHref = href ?? _platformLocation.getBaseHrefFromDOM() ?? _originOf(_platformLocation);

  /// DI factory: injects [PlatformLocation] and the optional [APP_BASE_HREF].
  factory PathLocationStrategy.fromInjector() => PathLocationStrategy(
      inject<PlatformLocation>(PlatformLocation), inject<String?>(APP_BASE_HREF, optional: true));

  final PlatformLocation _platformLocation;
  final String _baseHref;
  final List<void Function()> _removeListenerFns = [];

  @override
  void ngOnDestroy() {
    while (_removeListenerFns.isNotEmpty) {
      _removeListenerFns.removeLast()();
    }
  }

  @override
  void onPopState(LocationChangeListener fn) {
    _removeListenerFns
      ..add(_platformLocation.onPopState(fn))
      ..add(_platformLocation.onHashChange(fn));
  }

  @override
  String getBaseHref() => _baseHref;

  @override
  String prepareExternalUrl(String internal) => joinWithSlash(_baseHref, internal);

  @override
  String path([bool includeHash = false]) {
    final pathname = _platformLocation.pathname + normalizeQueryParams(_platformLocation.search);
    final hash = _platformLocation.hash;
    return hash.isNotEmpty && includeHash ? '$pathname$hash' : pathname;
  }

  @override
  void pushState(Object? state, String title, String url, String queryParams) {
    final externalUrl = prepareExternalUrl(url + normalizeQueryParams(queryParams));
    _platformLocation.pushState(state, title, externalUrl);
  }

  @override
  void replaceState(Object? state, String title, String url, String queryParams) {
    final externalUrl = prepareExternalUrl(url + normalizeQueryParams(queryParams));
    _platformLocation.replaceState(state, title, externalUrl);
  }

  @override
  void forward() => _platformLocation.forward();

  @override
  void back() => _platformLocation.back();

  @override
  Object? getState() => _platformLocation.getState();

  @override
  void historyGo(int relativePosition) => _platformLocation.historyGo(relativePosition);
}

/// A [PathLocationStrategy] that removes trailing slashes from external URLs
/// (Angular's `NoTrailingSlashPathLocationStrategy`).
class NoTrailingSlashPathLocationStrategy extends PathLocationStrategy {
  NoTrailingSlashPathLocationStrategy(super.platformLocation, [super.href]);

  factory NoTrailingSlashPathLocationStrategy.fromInjector() => NoTrailingSlashPathLocationStrategy(
      inject<PlatformLocation>(PlatformLocation), inject<String?>(APP_BASE_HREF, optional: true));

  @override
  String prepareExternalUrl(String internal) {
    final path = _extractUrlPath(internal);
    if (path.endsWith('/') && path.length > 1) {
      internal = path.substring(0, path.length - 1) + internal.substring(path.length);
    }
    return super.prepareExternalUrl(internal);
  }
}

/// A [PathLocationStrategy] that ensures external URLs end with a slash
/// (Angular's `TrailingSlashPathLocationStrategy`).
class TrailingSlashPathLocationStrategy extends PathLocationStrategy {
  TrailingSlashPathLocationStrategy(super.platformLocation, [super.href]);

  factory TrailingSlashPathLocationStrategy.fromInjector() => TrailingSlashPathLocationStrategy(
      inject<PlatformLocation>(PlatformLocation), inject<String?>(APP_BASE_HREF, optional: true));

  @override
  String prepareExternalUrl(String internal) {
    final path = _extractUrlPath(internal);
    if (!path.endsWith('/')) {
      internal = '$path/${internal.substring(path.length)}';
    }
    return super.prepareExternalUrl(internal);
  }
}

String _extractUrlPath(String url) {
  for (var i = 0; i < url.length; i++) {
    final c = url.codeUnitAt(i);
    if (c == 0x3F /* ? */ || c == 0x23 /* # */) return url.substring(0, i);
  }
  return url;
}

/// A [LocationStrategy] that represents its state in the hash fragment of the
/// browser's URL (Angular's `HashLocationStrategy`).
class HashLocationStrategy extends LocationStrategy implements OnDestroy {
  HashLocationStrategy(this._platformLocation, [String? baseHref]) : _baseHref = baseHref ?? '';

  /// DI factory: injects [PlatformLocation] and the optional [APP_BASE_HREF].
  factory HashLocationStrategy.fromInjector() => HashLocationStrategy(
      inject<PlatformLocation>(PlatformLocation), inject<String?>(APP_BASE_HREF, optional: true));

  final PlatformLocation _platformLocation;
  final String _baseHref;
  final List<void Function()> _removeListenerFns = [];

  @override
  void ngOnDestroy() {
    while (_removeListenerFns.isNotEmpty) {
      _removeListenerFns.removeLast()();
    }
  }

  @override
  void onPopState(LocationChangeListener fn) {
    _removeListenerFns
      ..add(_platformLocation.onPopState(fn))
      ..add(_platformLocation.onHashChange(fn));
  }

  @override
  String getBaseHref() => _baseHref;

  @override
  String path([bool includeHash = false]) {
    // The hash value is always prefixed with a `#` and if it is empty then it
    // will stay empty.
    final path = _platformLocation.hash;
    return path.isNotEmpty ? path.substring(1) : path;
  }

  @override
  String prepareExternalUrl(String internal) {
    final url = joinWithSlash(_baseHref, internal);
    return url.isNotEmpty ? '#$url' : url;
  }

  @override
  void pushState(Object? state, String title, String path, String queryParams) {
    var url = prepareExternalUrl(path + normalizeQueryParams(queryParams));
    if (url.isEmpty) url = _platformLocation.pathname;
    _platformLocation.pushState(state, title, url);
  }

  @override
  void replaceState(Object? state, String title, String path, String queryParams) {
    var url = prepareExternalUrl(path + normalizeQueryParams(queryParams));
    if (url.isEmpty) url = _platformLocation.pathname;
    _platformLocation.replaceState(state, title, url);
  }

  @override
  void forward() => _platformLocation.forward();

  @override
  void back() => _platformLocation.back();

  @override
  Object? getState() => _platformLocation.getState();

  @override
  void historyGo(int relativePosition) => _platformLocation.historyGo(relativePosition);
}
