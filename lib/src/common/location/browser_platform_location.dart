// Port of the browser part of angular/packages/common/src/location/
// platform_location.ts (BrowserPlatformLocation). Browser-only library.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'platform_location.dart';

import '../util/js_values.dart';

/// [PlatformLocation] encapsulating all of the direct calls to the DOM APIs
/// (Angular's `BrowserPlatformLocation`).
///
/// History states are converted with `jsify` / `dartify`: the state passed
/// to [pushState]/[replaceState] must be made of JSON-like values (maps,
/// lists, strings, numbers, booleans, null).
class BrowserPlatformLocation extends PlatformLocation {
  BrowserPlatformLocation([web.Window? window])
      : _window = window ?? web.window,
        _location = (window ?? web.window).location,
        _history = (window ?? web.window).history;

  final web.Window _window;
  final web.Location _location;
  final web.History _history;

  @override
  String? getBaseHrefFromDOM() => _window.document.querySelector('base')?.getAttribute('href');

  @override
  void Function() onPopState(LocationChangeListener fn) {
    final listener = ((web.PopStateEvent e) {
      fn(LocationChangeEvent('popstate', dartOf(e.state), hasUAVisualTransition: _hasUAVisualTransition(e)));
    }).toJS;
    _window.addEventListener('popstate', listener);
    return () => _window.removeEventListener('popstate', listener);
  }

  @override
  void Function() onHashChange(LocationChangeListener fn) {
    final listener = ((web.Event e) {
      fn(LocationChangeEvent('hashchange', dartOf(_history.state)));
    }).toJS;
    _window.addEventListener('hashchange', listener);
    return () => _window.removeEventListener('hashchange', listener);
  }

  static bool _hasUAVisualTransition(web.PopStateEvent e) {
    final v = (e as JSObject).getProperty<JSAny?>('hasUAVisualTransition'.toJS);
    return v != null && v.isA<JSBoolean>() && (v as JSBoolean).toDart;
  }

  @override
  String get href => _location.href;

  @override
  String get protocol => _location.protocol;

  @override
  String get hostname => _location.hostname;

  @override
  String get port => _location.port;

  @override
  String get pathname => _location.pathname;

  @override
  String get search => _location.search;

  @override
  String get hash => _location.hash;

  set pathname(String newPath) => _location.pathname = newPath;

  @override
  void pushState(Object? state, String title, String url) => _history.pushState(state.jsify(), title, url);

  @override
  void replaceState(Object? state, String title, String url) => _history.replaceState(state.jsify(), title, url);

  @override
  void forward() => _history.forward();

  @override
  void back() => _history.back();

  @override
  void historyGo([int relativePosition = 0]) => _history.go(relativePosition);

  @override
  Object? getState() => dartOf(_history.state);
}
