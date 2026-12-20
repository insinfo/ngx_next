// Port of angular/packages/common/testing/src/mock_platform_location.ts
// and navigation/provide_fake_platform_navigation.ts.
import 'dart:convert';

import '../../../core/di/injector.dart';
import '../../navigation/platform_navigation.dart';
import '../../navigation/testing/fake_navigation.dart';
import '../../../platform/server/tokens.dart' show INITIAL_URL;
import '../platform_location.dart';
import '../subject.dart';
import '../url_parts.dart';

/// Mock platform location config (Angular's `MockPlatformLocationConfig`).
class MockPlatformLocationConfig {
  const MockPlatformLocationConfig({this.startUrl, this.appBaseHref});

  final String? startUrl;
  final String? appBaseHref;
}

/// Provider for mock platform location config (Angular's
/// `MOCK_PLATFORM_LOCATION_CONFIG`).
const InjectionToken<MockPlatformLocationConfig> MOCK_PLATFORM_LOCATION_CONFIG =
    InjectionToken<MockPlatformLocationConfig>('MOCK_PLATFORM_LOCATION_CONFIG');

final RegExp _verifyProtocol = RegExp(r'^((http[s]?|ftp):\/\/)');

class _UrlChange {
  const _UrlChange(this.hostname, this.protocol, this.port, this.pathname, this.search, this.hash, this.state);

  final String hostname;
  final String protocol;
  final String port;
  final String pathname;
  final String search;
  final String hash;
  final Object? state;

  _UrlChange withPath(_UrlChange parsed) =>
      _UrlChange(hostname, protocol, port, parsed.pathname, parsed.search, parsed.hash, parsed.state);
}

_UrlChange _parseUrl(String urlStr, String baseHref, Object? state) {
  final hasProtocol = _verifyProtocol.hasMatch(urlStr);
  final parsed = parseUrlParts(urlStr, base: hasProtocol ? null : parseUrlParts('http://empty.com/'));
  var pathname = parsed.pathname;
  if (pathname.isNotEmpty && baseHref.isNotEmpty && pathname.startsWith(baseHref)) {
    pathname = pathname.substring(baseHref.length);
  }
  return _UrlChange(
    hasProtocol ? parsed.hostname : '',
    hasProtocol ? parsed.protocol : '',
    hasProtocol ? parsed.port : '',
    pathname.isEmpty ? '/' : pathname,
    parsed.search,
    parsed.hash,
    state,
  );
}

/// A mock implementation of [PlatformLocation] (Angular's
/// `MockPlatformLocation`). History states are deep-copied through JSON as
/// in Angular (`JSON.parse(JSON.stringify(state))`).
class MockPlatformLocation extends PlatformLocation {
  MockPlatformLocation([MockPlatformLocationConfig? config]) {
    if (config != null) {
      _baseHref = config.appBaseHref ?? '';
      _urlChanges[0] = _parseChanges(null, config.startUrl ?? 'http://_empty_/', _baseHref);
    }
  }

  /// DI factory: reads [MOCK_PLATFORM_LOCATION_CONFIG] (optional).
  factory MockPlatformLocation.fromInjector() =>
      MockPlatformLocation(inject<MockPlatformLocationConfig?>(MOCK_PLATFORM_LOCATION_CONFIG, optional: true));

  String _baseHref = '';
  final Subject<LocationChangeEvent> _hashUpdate = Subject<LocationChangeEvent>();
  final Subject<LocationChangeEvent> _popStateSubject = Subject<LocationChangeEvent>();
  int _urlChangeIndex = 0;
  final List<_UrlChange> _urlChanges = <_UrlChange>[const _UrlChange('', '', '', '/', '', '', null)];

  @override
  String get hostname => _urlChanges[_urlChangeIndex].hostname;
  @override
  String get protocol => _urlChanges[_urlChangeIndex].protocol;
  @override
  String get port => _urlChanges[_urlChangeIndex].port;
  @override
  String get pathname => _urlChanges[_urlChangeIndex].pathname;
  @override
  String get search => _urlChanges[_urlChangeIndex].search;
  @override
  String get hash => _urlChanges[_urlChangeIndex].hash;

  Object? get state => _urlChanges[_urlChangeIndex].state;

  @override
  String getBaseHrefFromDOM() => _baseHref;

  @override
  void Function() onPopState(LocationChangeListener fn) {
    final subscription = _popStateSubject.listen(fn);
    return subscription.cancel;
  }

  @override
  void Function() onHashChange(LocationChangeListener fn) {
    final subscription = _hashUpdate.listen(fn);
    return subscription.cancel;
  }

  @override
  String get href {
    var url = '$protocol//$hostname${port.isNotEmpty ? ':$port' : ''}';
    url += '${pathname == '/' ? '' : pathname}$search$hash';
    return url;
  }

  /// Path, query and fragment of the current entry.
  String get url => '$pathname$search$hash';

  _UrlChange _parseChanges(Object? state, String url, [String baseHref = '']) {
    // When the `history.state` value is stored, it is always copied.
    final copied = state == null ? null : jsonDecode(jsonEncode(state));
    return _parseUrl(url, baseHref, copied);
  }

  @override
  void replaceState(Object? state, String title, String newUrl) {
    final parsed = _parseChanges(state, newUrl);
    _urlChanges[_urlChangeIndex] = _urlChanges[_urlChangeIndex].withPath(parsed);
  }

  @override
  void pushState(Object? state, String title, String newUrl) {
    final parsed = _parseChanges(state, newUrl);
    if (_urlChangeIndex > 0) {
      _urlChanges.removeRange(_urlChangeIndex + 1, _urlChanges.length);
    }
    _urlChanges.add(_urlChanges[_urlChangeIndex].withPath(parsed));
    _urlChangeIndex = _urlChanges.length - 1;
  }

  @override
  void forward() {
    final oldUrl = url;
    final oldHash = hash;
    if (_urlChangeIndex < _urlChanges.length - 1) _urlChangeIndex++;
    _emitEvents(oldHash, oldUrl);
  }

  @override
  void back() {
    final oldUrl = url;
    final oldHash = hash;
    if (_urlChangeIndex > 0) _urlChangeIndex--;
    _emitEvents(oldHash, oldUrl);
  }

  @override
  void historyGo([int relativePosition = 0]) {
    final oldUrl = url;
    final oldHash = hash;
    final nextPageIndex = _urlChangeIndex + relativePosition;
    if (nextPageIndex >= 0 && nextPageIndex < _urlChanges.length) {
      _urlChangeIndex = nextPageIndex;
    }
    _emitEvents(oldHash, oldUrl);
  }

  @override
  Object? getState() => state;

  /// Browsers are inconsistent in when they fire events and perform the
  /// state updates. The most easiest thing to do in our mock is
  /// synchronous and that happens to match Firefox and Chrome, at least
  /// somewhat closely.
  void _emitEvents(String oldHash, String oldUrl) {
    _popStateSubject.add(LocationChangeEvent('popstate', getState(), oldUrl: oldUrl, newUrl: url));
    if (oldHash != hash) {
      _hashUpdate.add(LocationChangeEvent('hashchange', null, oldUrl: oldUrl, newUrl: url));
    }
  }
}

/// A [PlatformLocation] on a [FakeNavigation] (Angular's
/// `ɵFakeNavigationPlatformLocation`).
class FakeNavigationPlatformLocation extends PlatformLocation {
  FakeNavigationPlatformLocation() : _navigation = _injectFakeNavigation();

  final FakeNavigation _navigation;
  final MockPlatformLocationConfig? _config =
      inject<MockPlatformLocationConfig?>(MOCK_PLATFORM_LOCATION_CONFIG, optional: true);

  static FakeNavigation _injectFakeNavigation() {
    final navigation = inject<PlatformNavigation>(PlatformNavigation);
    if (navigation is FakeNavigation) return navigation;
    throw StateError('FakeNavigationPlatformLocation cannot be used without FakeNavigation. Use '
        '`provideFakePlatformNavigation` to have all these services provided together.');
  }

  UrlParts get _url => parseUrlParts(_navigation.currentEntry.url);

  @override
  String getBaseHrefFromDOM() => _config?.appBaseHref ?? '';

  @override
  void Function() onPopState(LocationChangeListener fn) => _navigation.onPopState(fn);

  @override
  void Function() onHashChange(LocationChangeListener fn) => _navigation.onHashChange(fn);

  @override
  String get href => _navigation.currentEntry.url;
  @override
  String get protocol => _url.protocol;
  @override
  String get hostname => _url.hostname;
  @override
  String get port => _url.port;
  @override
  String get pathname => _url.pathname;
  @override
  String get search => _url.search;
  @override
  String get hash => _url.hash;

  @override
  void pushState(Object? state, String title, String url) => _navigation.pushState(state, title, url);

  @override
  void replaceState(Object? state, String title, String url) => _navigation.replaceState(state, title, url);

  @override
  void forward() => _navigation.forward().ignore();

  @override
  void back() => _navigation.back().ignore();

  @override
  void historyGo([int relativePosition = 0]) => _navigation.go(relativePosition);

  @override
  Object? getState() => _navigation.currentEntry.getHistoryState();
}

final InjectionToken<FakeNavigation> _fakeNavigation = InjectionToken<FakeNavigation>('fakeNavigation', factory: () {
  final config = inject<MockPlatformLocationConfig?>(MOCK_PLATFORM_LOCATION_CONFIG, optional: true);
  final startUrl = config?.startUrl ?? inject<String?>(INITIAL_URL, optional: true) ?? '/';
  return FakeNavigation(parseUrlParts(startUrl, base: parseUrlParts('http://_empty_/')).href)
    ..setSynchronousTraversalsForTesting(true);
});

/// Provides a [FakeNavigation], a [PlatformLocation] that uses it and the
/// support of precommit handlers (Angular's `ɵprovideFakePlatformNavigation`).
/// `TestBed` provides it by default.
///
/// The start URL comes from [MOCK_PLATFORM_LOCATION_CONFIG], or else from
/// `INITIAL_URL`.
List<Object> provideFakePlatformNavigation() => <Object>[
      FactoryProvider(PlatformNavigation, () => inject<FakeNavigation>(_fakeNavigation)),
      const ClassProvider(PlatformLocation, FakeNavigationPlatformLocation.new),
      const ValueProvider(PRECOMMIT_HANDLER_SUPPORTED, true),
    ];
