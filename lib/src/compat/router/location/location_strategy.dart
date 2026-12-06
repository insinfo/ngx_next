// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/src/location/location_strategy.dart`
// (AngularDart router).
//
// ngx_next: `onPopState` listeners receive the platform-neutral
// [LocationChangeEvent] of the ngx_next location services (the DOM `Event`
// of ngrouter / `package:web` of ngx_router is not available on the server
// and the VM); it has the `type` ('popstate') and the history `state`.

import '../../../common/location/location_strategy.dart' show APP_BASE_HREF;
import '../../../common/location/platform_location.dart' show LocationChangeEvent;
import '../../../core/di/injector.dart' show InjectionToken;

/// `LocationStrategy` is responsible for representing and reading route state
/// from the browser's URL. Angular provides two strategies:
/// [HashLocationStrategy] and [PathLocationStrategy] (default).
///
/// This is used under the hood of the [Location] service.
///
/// Applications should use the [Router] or [Location] services to
/// interact with application route state.
///
/// For instance, [HashLocationStrategy] produces URLs like
/// `http://example.com#/foo`, and [PathLocationStrategy] produces
/// `http://example.com/foo` as an equivalent URL.
///
/// See these two classes for more.
abstract class LocationStrategy {
  String path();
  String hash();
  String prepareExternalUrl(String internal);
  void pushState(Object? state, String title, String url, String queryParams);
  void replaceState(
      Object? state, String title, String url, String queryParams);
  void forward();
  void back();
  void onPopState(void Function(LocationChangeEvent event) fn);
  String getBaseHref();
}

/// The [appBaseHref] token represents the base HREF to be used for the router.
///
/// For example, if your site is at `/my/app` on your host:
/// ```dart
/// const ValueProvider.forToken(appBaseHref, '/my/app');
/// ```
///
/// ngx_next: this is the `APP_BASE_HREF` token of the ngx_next location
/// services, so one provider configures both.
const InjectionToken<String> appBaseHref = APP_BASE_HREF;
