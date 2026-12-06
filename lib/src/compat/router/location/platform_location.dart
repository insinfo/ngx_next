// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/src/location/platform_location.dart`
// (AngularDart router).
//
// ngx_next: listeners receive the platform-neutral [LocationChangeEvent]
// (see location_strategy.dart).

import '../../../common/location/platform_location.dart' show LocationChangeEvent;

/// This class should not be used directly by an application developer. Instead, use
/// [Location].
///
/// `PlatformLocation` encapsulates all calls to DOM apis, which allows the Router to be platform
/// agnostic.
/// This means that we can have different implementation of `PlatformLocation` for the different
/// platforms
/// that angular supports. For example, the default `PlatformLocation` is {@link
/// BrowserPlatformLocation},
/// however when you run your app in a WebWorker you use [WebWorkerPlatformLocation].
///
/// The `PlatformLocation` class is used directly by all implementations of [LocationStrategy]
/// when
/// they need to interact with the DOM apis like pushState, popState, etc...
///
/// [LocationStrategy] in turn is used by the [Location] service which is used directly
/// by
/// the [Router] in order to navigate between routes. Since all interactions between {@link
/// Router} /
/// [Location] / [LocationStrategy] and DOM apis flow through the `PlatformLocation`
/// class
/// they are all platform independent.
abstract class PlatformLocation {
  String? getBaseHrefFromDOM();
  void onPopState(void Function(LocationChangeEvent event) fn);
  void onHashChange(void Function(LocationChangeEvent event) fn);
  String get pathname;
  String get search;
  String get hash;
  void replaceState(Object? state, String title, String? url);
  void pushState(Object? state, String title, String? url);
  void forward();
  void back();
}
