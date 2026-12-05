// Port of angular/packages/common/testing/src/location_mock.ts.
import 'dart:async';

import '../location.dart';
import '../location_strategy.dart';
import '../subject.dart';
import '../util.dart' as util;

/// A spy for [Location] that allows tests to fire simulated location events
/// (Angular's `SpyLocation`).
class SpyLocation implements Location {
  SpyLocation();

  /// The URLs passed to [go] / [replaceState] (prefixed with `replace: `)
  /// and simulated hash changes (prefixed with `hash: `).
  List<String> urlChanges = <String>[];

  final List<_LocationState> _history = <_LocationState>[_LocationState('', '', null)];
  int _historyIndex = 0;

  final Subject<PopStateEvent> _subject = Subject<PopStateEvent>();
  String _basePath = '';

  /// Unused by the spy; kept for API parity.
  LocationStrategy? locationStrategy;

  List<void Function(String url, Object? state)> _urlChangeListeners = <void Function(String, Object?)>[];
  StreamSubscription<PopStateEvent>? _urlChangeSubscription;

  @override
  void ngOnDestroy() {
    _urlChangeSubscription?.cancel();
    _urlChangeListeners = <void Function(String, Object?)>[];
  }

  void setInitialPath(String url) {
    _history[_historyIndex].path = url;
  }

  void setBaseHref(String url) {
    _basePath = url;
  }

  @override
  String path([bool includeHash = false]) => _history[_historyIndex].path;

  @override
  Object? getState() => _history[_historyIndex].state;

  @override
  bool isCurrentPathEqualTo(String path, [String query = '']) {
    final givenPath = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    final current = this.path();
    final currPath = current.endsWith('/') ? current.substring(0, current.length - 1) : current;
    return currPath == givenPath + (query.isNotEmpty ? '?$query' : '');
  }

  /// Simulates a `popstate` to [pathname].
  void simulateUrlPop(String pathname) {
    _subject.add(PopStateEvent(url: pathname, pop: true, type: 'popstate'));
  }

  /// Simulates a hash change to [pathname] (a `popstate` then a
  /// `hashchange`, as browsers do).
  void simulateHashChange(String pathname) {
    final path = prepareExternalUrl(pathname);
    _pushHistory(path, '', null);
    urlChanges.add('hash: $pathname');
    // the browser will automatically fire popstate event before each
    // `hashchange` event, so we need to simulate it.
    _subject.add(PopStateEvent(url: pathname, pop: true, type: 'popstate'));
    _subject.add(PopStateEvent(url: pathname, pop: true, type: 'hashchange'));
  }

  @override
  String prepareExternalUrl(String url) {
    if (url.isNotEmpty && !url.startsWith('/')) url = '/$url';
    return _basePath + url;
  }

  @override
  void go(String path, [String query = '', Object? state]) {
    path = prepareExternalUrl(path);
    _pushHistory(path, query, state);
    final locationState = _history[_historyIndex - 1];
    if (locationState.path == path && locationState.query == query) return;
    final url = path + (query.isNotEmpty ? '?$query' : '');
    urlChanges.add(url);
    _notifyUrlChangeListeners(path + util.normalizeQueryParams(query), state);
  }

  @override
  void replaceState(String path, [String query = '', Object? state]) {
    path = prepareExternalUrl(path);
    final history = _history[_historyIndex];
    history.state = state;
    if (history.path == path && history.query == query) return;
    history.path = path;
    history.query = query;
    final url = path + (query.isNotEmpty ? '?$query' : '');
    urlChanges.add('replace: $url');
    _notifyUrlChangeListeners(path + util.normalizeQueryParams(query), state);
  }

  @override
  void forward() {
    if (_historyIndex < _history.length - 1) {
      _historyIndex++;
      _emitPop();
    }
  }

  @override
  void back() {
    if (_historyIndex > 0) {
      _historyIndex--;
      _emitPop();
    }
  }

  @override
  void historyGo([int relativePosition = 0]) {
    final nextPageIndex = _historyIndex + relativePosition;
    if (nextPageIndex >= 0 && nextPageIndex < _history.length) {
      _historyIndex = nextPageIndex;
      _emitPop();
    }
  }

  void _emitPop() {
    _subject.add(PopStateEvent(url: path(), state: getState(), pop: true, type: 'popstate'));
  }

  @override
  void Function() onUrlChange(void Function(String url, Object? state) fn) {
    _urlChangeListeners.add(fn);
    _urlChangeSubscription ??= subscribe((v) => _notifyUrlChangeListeners(v.url, v.state));
    return () {
      _urlChangeListeners.remove(fn);
      if (_urlChangeListeners.isEmpty) {
        _urlChangeSubscription?.cancel();
        _urlChangeSubscription = null;
      }
    };
  }

  void _notifyUrlChangeListeners(String? url, Object? state) {
    for (final fn in List.of(_urlChangeListeners)) {
      fn(url ?? '', state);
    }
  }

  @override
  StreamSubscription<PopStateEvent> subscribe(void Function(PopStateEvent value) onNext,
          {Function? onError, void Function()? onDone}) =>
      _subject.listen(onNext, onError: onError, onDone: onDone);

  @override
  Stream<PopStateEvent> get popStateEvents => _subject;

  /// Angular's spy returns `null` here; the spy keeps URLs as given.
  @override
  String normalize(String url) => url;

  void _pushHistory(String path, String query, Object? state) {
    if (_historyIndex > 0) {
      _history.removeRange(_historyIndex + 1, _history.length);
    }
    _history.add(_LocationState(path, query, state));
    _historyIndex = _history.length - 1;
  }
}

class _LocationState {
  _LocationState(this.path, this.query, this.state);

  String path;
  String query;
  Object? state;
}
