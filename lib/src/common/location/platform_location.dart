// Port of angular/packages/common/src/location/platform_location.ts
// (platform-neutral part; the browser implementation lives in
// browser_platform_location.dart, the server one in
// server_platform_location.dart).
import 'dart:async';

import '../../core/di/injector.dart';

/// A DI token that resolves to a `Future` which completes when the location
/// is ready (Angular's `LOCATION_INITIALIZED`).
const InjectionToken<Future<Object?>> LOCATION_INITIALIZED =
    InjectionToken<Future<Object?>>('Location Initialized');

/// A serializable version of the event from `onPopState` or `onHashChange`
/// (Angular's `LocationChangeEvent`).
class LocationChangeEvent {
  const LocationChangeEvent(this.type, this.state,
      {this.hasUAVisualTransition = false, this.oldUrl, this.newUrl});

  /// `'popstate'` or `'hashchange'`.
  final String type;
  final Object? state;

  /// Whether the user agent already performed a visual transition for this
  /// history traversal.
  final bool hasUAVisualTransition;

  /// Set by mock and server implementations.
  final String? oldUrl;
  final String? newUrl;

  @override
  String toString() => 'LocationChangeEvent($type, $state)';
}

typedef LocationChangeListener = void Function(LocationChangeEvent event);

/// Encapsulates all calls to DOM APIs, which allows the Router to be
/// platform-agnostic (Angular's `PlatformLocation`).
///
/// The browser platform uses [BrowserPlatformLocation], the server platform
/// [ServerPlatformLocation] fed from the requested URL, and tests
/// `MockPlatformLocation`.
abstract class PlatformLocation {
  const PlatformLocation();

  /// The `href` of the document's `<base>` element, if any.
  String? getBaseHrefFromDOM();
  Object? getState();

  /// Returns a function that, when executed, removes the `popstate` listener.
  void Function() onPopState(LocationChangeListener fn);

  /// Returns a function that, when executed, removes the `hashchange`
  /// listener.
  void Function() onHashChange(LocationChangeListener fn);

  String get href;
  String get protocol;
  String get hostname;
  String get port;
  String get pathname;
  String get search;
  String get hash;

  void replaceState(Object? state, String title, String url);
  void pushState(Object? state, String title, String url);
  void forward();
  void back();

  void historyGo(int relativePosition) {
    throw UnsupportedError('Not implemented');
  }
}
