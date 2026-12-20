// Port of angular/packages/common/src/location/location.ts.
import 'dart:async';

import '../../core/di/injector.dart';
import 'location_strategy.dart';
import 'subject.dart';
import 'util.dart' as util;

/// A `popstate`/`hashchange` notification from [Location.subscribe]
/// (Angular's `PopStateEvent`).
class PopStateEvent {
  const PopStateEvent({this.pop, this.state, this.type, this.url, this.hasUAVisualTransition = false});

  final bool? pop;
  final Object? state;

  /// `'popstate'` or `'hashchange'`.
  final String? type;
  final String? url;
  final bool hasUAVisualTransition;

  @override
  String toString() => 'PopStateEvent(type: $type, url: $url, state: $state)';
}

/// A service that applications can use to interact with a browser's URL
/// (Angular's `Location`).
///
/// Depending on the [LocationStrategy] used, `Location` persists to the URL's
/// path or the URL's hash segment.
class Location implements OnDestroy {
  Location(LocationStrategy locationStrategy) : _locationStrategy = locationStrategy {
    final baseHref = _locationStrategy.getBaseHref();
    // Note: This class's interaction with base HREF does not fully follow the
    // rules outlined in the spec https://www.freesoft.org/CIE/RFC/1808/18.htm.
    _basePath = _stripOrigin(util.stripTrailingSlash(_stripIndexHtml(baseHref)));
    _locationStrategy.onPopState((ev) {
      _subject.add(PopStateEvent(
        url: path(true),
        pop: true,
        state: ev.state,
        type: ev.type,
        hasUAVisualTransition: ev.hasUAVisualTransition,
      ));
    });
  }

  /// DI factory (Angular's `createLocation`).
  factory Location.fromInjector() => Location(inject<LocationStrategy>(LocationStrategy));

  final Subject<PopStateEvent> _subject = Subject<PopStateEvent>();
  late final String _basePath;
  final LocationStrategy _locationStrategy;
  List<void Function(String url, Object? state)> _urlChangeListeners = [];
  StreamSubscription<PopStateEvent>? _urlChangeSubscription;

  @override
  void ngOnDestroy() {
    _urlChangeSubscription?.cancel();
    _urlChangeListeners = [];
  }

  /// Normalizes the URL path for this location. When [includeHash] is true,
  /// the hash fragment is included.
  String path([bool includeHash = false]) => normalize(_locationStrategy.path(includeHash));

  /// Reports the current state of the location history.
  Object? getState() => _locationStrategy.getState();

  /// Normalizes the given path and compares to the current normalized path.
  bool isCurrentPathEqualTo(String path, [String query = '']) =>
      this.path() == normalize(path + util.normalizeQueryParams(query));

  /// Normalizes a URL path by stripping any trailing slashes and the base
  /// path.
  String normalize(String url) =>
      util.stripTrailingSlash(_stripBasePath(_basePath, _stripIndexHtml(url)));

  /// Normalizes an external URL path. If the given URL doesn't begin with a
  /// leading slash (`'/'`), adds one before normalizing. Adds a hash if
  /// `HashLocationStrategy` is in use, or the `APP_BASE_HREF` if the
  /// `PathLocationStrategy` is in use.
  String prepareExternalUrl(String url) {
    if (url.isNotEmpty && url[0] != '/') {
      url = '/$url';
    }
    return _locationStrategy.prepareExternalUrl(url);
  }

  /// Changes the browser's URL to a normalized version of a given URL, and
  /// pushes a new item onto the platform's history (`pushState`).
  void go(String path, [String query = '', Object? state]) {
    _locationStrategy.pushState(state, '', path, query);
    notifyUrlChangeListeners(prepareExternalUrl(path + util.normalizeQueryParams(query)), state);
  }

  /// Changes the browser's URL and replaces the top item on the platform's
  /// history stack (`replaceState`).
  void replaceState(String path, [String query = '', Object? state]) {
    _locationStrategy.replaceState(state, '', path, query);
    notifyUrlChangeListeners(prepareExternalUrl(path + util.normalizeQueryParams(query)), state);
  }

  /// Navigates forward in the platform's history.
  void forward() => _locationStrategy.forward();

  /// Navigates back in the platform's history.
  void back() => _locationStrategy.back();

  /// Navigate to a specific page from session history, identified by its
  /// relative position to the current page.
  void historyGo([int relativePosition = 0]) => _locationStrategy.historyGo(relativePosition);

  /// Registers a URL change listener. Use to catch updates performed by the
  /// Angular framework that are not detectable through "popstate" or
  /// "hashchange" events. Returns a function that unregisters the listener.
  void Function() onUrlChange(void Function(String url, Object? state) fn) {
    final remove = addUrlChangeListener(fn);
    _urlChangeSubscription ??= subscribe((v) => notifyUrlChangeListeners(v.url, v.state));
    return () {
      remove();
      if (_urlChangeListeners.isEmpty) {
        _urlChangeSubscription?.cancel();
        _urlChangeSubscription = null;
      }
    };
  }

  /// Subscribes to the platform's `popState` events.
  ///
  /// Note: `Location.go()` does not trigger the `popState` event in the
  /// browser. Use [onUrlChange] to subscribe to URL changes instead.
  StreamSubscription<PopStateEvent> subscribe(void Function(PopStateEvent value) onNext,
          {Function? onError, void Function()? onDone}) =>
      _subject.listen(onNext, onError: onError, onDone: onDone);

  /// The `popstate`/`hashchange` events as a stream.
  Stream<PopStateEvent> get popStateEvents => _subject;

  /// Normalizes URL parameters by prepending with `?` if needed.
  static String normalizeQueryParams(String params) => util.normalizeQueryParams(params);

  /// Joins two parts of a URL with a slash if needed.
  static String joinWithSlash(String start, String end) => util.joinWithSlash(start, end);

  /// Removes a trailing slash from a URL string if needed.
  static String stripTrailingSlash(String url) => util.stripTrailingSlash(url);
}

/// The URL change listeners of [Location], for its Navigation API
/// implementation.
extension LocationUrlChangeListeners on Location {
  /// Adds a listener of [notifyUrlChangeListeners].
  void Function() addUrlChangeListener(void Function(String url, Object? state) fn) {
    _urlChangeListeners.add(fn);
    return () => _urlChangeListeners.remove(fn);
  }

  /// Calls the listeners of [onUrlChange].
  void notifyUrlChangeListeners(String? url, Object? state) {
    for (final fn in List.of(_urlChangeListeners)) {
      fn(url ?? '', state);
    }
  }
}

String _stripBasePath(String basePath, String url) {
  if (basePath.isEmpty || !url.startsWith(basePath)) return url;
  final strippedUrl = url.substring(basePath.length);
  if (strippedUrl.isEmpty || const ['/', ';', '?', '#'].contains(strippedUrl[0])) {
    return strippedUrl;
  }
  return url;
}

String _stripIndexHtml(String url) =>
    url.endsWith('/index.html') ? url.substring(0, url.length - '/index.html'.length) : url;

final RegExp _absoluteUrl = RegExp(r'^(https?:)?//');
final RegExp _authority = RegExp(r'//[^/]+');

String _stripOrigin(String baseHref) {
  if (_absoluteUrl.hasMatch(baseHref)) {
    final parts = baseHref.split(_authority);
    return parts.length > 1 ? parts[1] : '';
  }
  return baseHref;
}
