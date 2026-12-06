// Port of angular/packages/platform-server/src/location.ts
// (ServerPlatformLocation): URL state for server-side rendering, fed from the
// requested URL. Implements `pathname`, `search` and `hash` but not the state
// stack. Pure Dart: usable on any platform.
import 'dart:async';

import '../../core/di/injector.dart';
import '../../core/render/dom_adapter.dart';
import '../../platform/server/tokens.dart' show INITIAL_URL;
import 'platform_location.dart';
import 'subject.dart';
import 'url_parts.dart';

/// The origin used when the requested URL is relative.
const String defaultServerOrigin = 'http://localhost';

/// Server-side [PlatformLocation] (Angular's `ServerPlatformLocation`).
///
/// [pushState] and [replaceState] update the URL (the router calls them when
/// it commits a navigation, including redirects), so after rendering
/// [url]/[href] hold the final URL of the page. Servers can compare it with
/// the requested URL to issue HTTP redirects (see `ServerRoutingResult` in
/// the router).
class ServerPlatformLocation extends PlatformLocation {
  ServerPlatformLocation({String url = '/', String? baseHref, String origin = defaultServerOrigin})
      : _baseHref = baseHref {
    final originParts = parseUrlParts(origin);
    final base = UrlParts(originParts.protocol, originParts.hostname, originParts.port, '/', '', '');
    _parts = parseUrlParts(url.isEmpty ? '/' : url, base: base);
    // The origin of the page is the requested URL's (an absolute URL brings
    // its own, as the server document's location does in Angular).
    _origin = UrlParts(_parts.protocol, _parts.hostname, _parts.port, '/', '', '');
    requestedUrl = _parts.url;
  }

  /// DI factory: reads the requested URL from `INITIAL_URL` (provided by
  /// `renderApplication`) and the `<base href>` from the `DomAdapter`.
  factory ServerPlatformLocation.fromInjector() {
    final url = inject<String?>(INITIAL_URL, optional: true) ?? '/';
    final dom = inject<DomAdapter?>(DomAdapter, optional: true);
    return ServerPlatformLocation(url: url, baseHref: dom?.getBaseHref());
  }

  final String? _baseHref;
  late final UrlParts _origin;
  late UrlParts _parts;

  /// The path, query and fragment of the URL that was requested.
  late final String requestedUrl;

  final Subject<LocationChangeEvent> _hashUpdate = Subject<LocationChangeEvent>();

  @override
  String? getBaseHrefFromDOM() => _baseHref;

  @override
  void Function() onPopState(LocationChangeListener fn) {
    // No-op: a state stack is not implemented, so no events will ever come.
    return () {};
  }

  @override
  void Function() onHashChange(LocationChangeListener fn) {
    final sub = _hashUpdate.listen(fn);
    return sub.cancel;
  }

  @override
  String get href => _parts.href;
  @override
  String get protocol => _parts.protocol;
  @override
  String get hostname => _parts.hostname;
  @override
  String get port => _parts.port;
  @override
  String get pathname => _parts.pathname;
  @override
  String get search => _parts.search;
  @override
  String get hash => _parts.hash;

  /// Path, query and fragment of the current URL.
  String get url => _parts.url;

  @override
  void replaceState(Object? state, String title, String newUrl) {
    final oldUrl = url;
    final next = parseUrlParts(newUrl, base: _parts);
    if (next.origin != _origin.origin) {
      throw StateError('URL $newUrl changed origin unexpectedly. This is suspicious and may indicate '
          'a security bypass attempt.');
    }
    if (next.pathname.startsWith('//')) {
      throw StateError('Protocol relative URLs are not allowed in this context. URL: $newUrl');
    }
    final oldHash = _parts.hash;
    _parts = next;
    if (oldHash != next.hash) {
      final newUrlValue = url;
      scheduleMicrotask(() => _hashUpdate
          .add(LocationChangeEvent('hashchange', null, oldUrl: oldUrl, newUrl: newUrlValue)));
    }
  }

  @override
  void pushState(Object? state, String title, String newUrl) => replaceState(state, title, newUrl);

  @override
  void forward() => throw UnsupportedError('Not implemented');

  @override
  void back() => throw UnsupportedError('Not implemented');

  /// The history API isn't available on the server.
  @override
  Object? getState() => null;
}
