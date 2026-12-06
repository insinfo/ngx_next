// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/src/location/browser_platform_location.dart`
// and `lib/src/location/base_href.dart` (AngularDart router).
//
// ngx_next: the DOM calls are delegated to the `PlatformLocation` of the
// ngx_next location services: `window.location` / `window.history` in the
// browser, the requested URL (`INITIAL_URL`) when rendering on the server.

import '../../../common/location/injectables.dart' show ensureLocationInjectables;
import '../../../common/location/platform_defaults_vm.dart'
    if (dart.library.js_interop) '../../../common/location/platform_defaults_web.dart'
    show createDefaultPlatformLocation;
import '../../../common/location/platform_location.dart' as core;
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart' show Injectable, Optional;
import 'platform_location.dart';

/// `PlatformLocation` encapsulates all of the direct calls to platform APIs.
/// This class should not be used directly by an application developer. Instead, use
/// [Location].
///
/// ngx_next: [platformLocation] is the ngx_next `PlatformLocation` the calls
/// are delegated to; by default the one of the platform (the browser's
/// location and history, or the server's requested URL).
// TODO(compat): ngrouter's public `location` field (the DOM
// `window.location`) and the `pathname` setter are not provided: they are
// browser-only, and this class also runs on the server.
@Injectable(providedIn: null)
class BrowserPlatformLocation extends PlatformLocation {
  final core.PlatformLocation _platformLocation;

  BrowserPlatformLocation([@Optional() core.PlatformLocation? platformLocation])
      : _platformLocation = platformLocation ?? _defaultPlatformLocation();

  @override
  String? getBaseHrefFromDOM() {
    final href = _platformLocation.getBaseHrefFromDOM();
    if (href == null) {
      return null;
    }
    return _relativePath(href);
  }

  // Based on urlUtils.js in AngularJS 1 (ngrouter resolves [url] with an
  // anchor element and reads its `pathname`).
  String _relativePath(String url) {
    final base = Uri.tryParse(_platformLocation.href);
    final resolved = base != null ? base.resolve(url) : Uri.tryParse(url);
    final pathname = resolved?.path ?? url;
    return (pathname.isEmpty || pathname[0] == '/') ? pathname : '/$pathname';
  }

  @override
  void onPopState(void Function(core.LocationChangeEvent event) fn) {
    _platformLocation.onPopState(fn);
  }

  @override
  void onHashChange(void Function(core.LocationChangeEvent event) fn) {
    _platformLocation.onHashChange(fn);
  }

  @override
  String get pathname {
    return _platformLocation.pathname;
  }

  @override
  String get search {
    return _platformLocation.search;
  }

  @override
  String get hash {
    return _platformLocation.hash;
  }

  @override
  void pushState(Object? state, String title, String? url) {
    // A null URL keeps the current one (`history.pushState(state, title)`).
    _platformLocation.pushState(state, title, url ?? _platformLocation.href);
  }

  @override
  void replaceState(Object? state, String title, String? url) {
    _platformLocation.replaceState(state, title, url ?? _platformLocation.href);
  }

  @override
  void forward() {
    _platformLocation.forward();
  }

  @override
  void back() {
    _platformLocation.back();
  }
}

/// The `PlatformLocation` of the current injector, or the platform's default
/// one.
core.PlatformLocation _defaultPlatformLocation() {
  ensureLocationInjectables();
  final injector = getCurrentInjector();
  if (injector != null) {
    final platformLocation = injector.get<core.PlatformLocation?>(core.PlatformLocation, optional: true);
    if (platformLocation != null) return platformLocation;
  }
  return runInInjectionContext(injector ?? Injector.nullInjector, createDefaultPlatformLocation);
}
