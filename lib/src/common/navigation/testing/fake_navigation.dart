// Port of
// angular/packages/core/primitives/dom-navigation/testing/fake_navigation.ts.
//
// Differences with Angular: listeners are registered with the `on*` methods of
// [PlatformNavigation] and kept in Dart lists, because the fake also runs in
// the VM, without a DOM. `popstate` and `hashchange` are therefore delivered
// to the [PlatformLocation] of the test only, not to the window.
import 'dart:async';
import 'dart:convert';

import '../../../core/resource/resource.dart' show ResourceAbortController, ResourceAbortSignal;
import '../../location/platform_location.dart' show LocationChangeEvent;
import '../../location/url_parts.dart';
import '../platform_navigation.dart';

/// An error of the Navigation API (the DOM's `DOMException`).
class FakeNavigationException implements Exception {
  const FakeNavigationException(this.message, this.name);

  final String message;

  /// `'AbortError'`, `'InvalidStateError'` or `'SecurityError'`.
  final String name;

  @override
  String toString() => '$name: $message';
}

/// Listeners of one event type, called like those of an `EventTarget`: errors
/// are reported to the zone and do not stop the other listeners.
class _Listeners<E> {
  List<void Function(E event)> _listeners = const [];

  void Function() add(void Function(E event) listener, {bool once = false}) {
    late final void Function(E event) entry;
    void remove() => _listeners = [
          for (final l in _listeners)
            if (!identical(l, entry)) l,
        ];
    entry = once
        ? (event) {
            remove();
            listener(event);
          }
        : (event) => listener(event);
    _listeners = [..._listeners, entry];
    return remove;
  }

  void dispatch(E event) {
    for (final listener in _listeners) {
      // Removed by a previous listener of this event.
      if (!_listeners.contains(listener)) continue;
      try {
        listener(event);
      } catch (e, st) {
        Zone.current.handleUncaughtError(e, st);
      }
    }
  }
}

/// Fake implementation of the history and navigation behavior of browsers. It
/// emulates things like the delay of traversals.
class FakeNavigation extends PlatformNavigation {
  FakeNavigation(String startUrl) {
    setInitialEntryForTesting(startUrl);
  }

  final List<FakeNavigationHistoryEntry> _entries = [];
  int _currentEntryIndex = 0;

  _Transition? _transition;
  FakeNavigateEvent? _navigateEvent;

  /// Pending traversals, to reuse the traversals to the same entry.
  final Map<String, _NavigationResult> _traversalQueue = {};

  /// Completes when the previous traversals have finished.
  Future<void> _nextTraversal = Future<void>.value();

  /// The index that each unresolved traversal leads to, used by [go].
  List<int> _prospectiveDestinations = [];

  bool _synchronousTraversals = false;
  bool _canSetInitialEntry = true;

  /// The next unique id of an entry. Replacing an entry creates a new id.
  int _nextId = 0;

  /// The next unique key of an entry. Replacing an entry keeps the key.
  int _nextKey = 0;

  bool _disposed = false;

  _Listeners<NavigateEvent> _navigate = _Listeners();
  _Listeners<void> _navigateSuccess = _Listeners();
  _Listeners<Object?> _navigateError = _Listeners();
  _Listeners<NavigationCurrentEntryChangeEvent> _currentEntryChange = _Listeners();
  final _Listeners<LocationChangeEvent> _popState = _Listeners();
  final _Listeners<LocationChangeEvent> _hashChange = _Listeners();

  /// Sets the initial entry. Only allowed before any navigation.
  void setInitialEntryForTesting(String url, {Object? historyState, Object? state}) {
    if (!_canSetInitialEntry) {
      throw StateError('setInitialEntryForTesting can only be called before any navigation has occurred');
    }
    final current = _entries.isEmpty ? null : _entries[0];
    final entry = FakeNavigationHistoryEntry._(
      parseUrlParts(url).href,
      index: 0,
      key: current?.key ?? '${_nextKey++}',
      id: current?.id ?? '${_nextId++}',
      sameDocument: true,
      historyState: historyState,
      state: state,
    );
    if (_entries.isEmpty) {
      _entries.add(entry);
    } else {
      _entries[0] = entry;
    }
  }

  /// Whether [setInitialEntryForTesting] is still allowed.
  bool canSetInitialEntryForTesting() => _canSetInitialEntry;

  /// Whether traversals are synchronous instead of emulating the
  /// communication between processes.
  void setSynchronousTraversalsForTesting(bool synchronousTraversals) =>
      _synchronousTraversals = synchronousTraversals;

  @override
  FakeNavigationHistoryEntry get currentEntry => _entries[_currentEntryIndex];

  @override
  bool get canGoBack => _currentEntryIndex > 0;

  @override
  bool get canGoForward => _currentEntryIndex < _entries.length - 1;

  @override
  PlatformNavigationTransition? get transition => _transition;

  @override
  List<FakeNavigationHistoryEntry> entries() => List.of(_entries);

  UrlParts get _currentUrl => parseUrlParts(currentEntry.url);

  @override
  NavigationResult navigate(
    String url, {
    Object? state,
    Object? info,
    NavigationHistoryBehavior history = NavigationHistoryBehavior.auto,
  }) {
    final fromUrl = _currentUrl;
    final toUrl = parseUrlParts(url, base: fromUrl);
    final navigationType = switch (history) {
      NavigationHistoryBehavior.auto => fromUrl.href == toUrl.href ? NavigationType.replace : NavigationType.push,
      NavigationHistoryBehavior.push => NavigationType.push,
      NavigationHistoryBehavior.replace => NavigationType.replace,
    };
    final hashChange = _isHashChange(fromUrl, toUrl);
    return _performNonTraverseNavigation(
      FakeNavigationDestination._(url: toUrl.href, state: state, sameDocument: hashChange),
      navigationType: navigationType,
      hashChange: hashChange,
      info: info,
    );
  }

  /// Equivalent to `history.pushState()`.
  void pushState(Object? data, String title, [String? url]) => _pushOrReplaceState(NavigationType.push, data, url);

  /// Equivalent to `history.replaceState()`.
  void replaceState(Object? data, String title, [String? url]) =>
      _pushOrReplaceState(NavigationType.replace, data, url);

  void _pushOrReplaceState(NavigationType navigationType, Object? data, String? url) {
    final fromUrl = _currentUrl;
    final toUrl = url == null || url.isEmpty ? fromUrl : parseUrlParts(url, base: fromUrl);
    _performNonTraverseNavigation(
      // Always in the same document, and without a Navigation API state.
      FakeNavigationDestination._(url: toUrl.href, sameDocument: true, historyState: data),
      navigationType: navigationType,
      hashChange: _isHashChange(fromUrl, toUrl),
    );
  }

  @override
  NavigationResult traverseTo(String key, {Object? info}) {
    final entry = _findEntry(key);
    if (entry == null) return _earlyErrorResult(const FakeNavigationException('Invalid key', 'InvalidStateError'));
    if (identical(entry, currentEntry)) {
      final done = Future<NavigationHistoryEntry>.value(entry);
      return NavigationResult(committed: () => done, finished: () => done);
    }
    if (_traversalQueue[entry.key] case final existing?) return existing.toResult();

    final hashChange = _isHashChange(_currentUrl, parseUrlParts(entry.url));
    final destination = _destinationOf(entry);
    _prospectiveDestinations.add(entry.index);
    final result = _NavigationResult();
    _traversalQueue[entry.key] = result;
    _runTraversal(() {
      _traversalQueue.remove(entry.key);
      _traverse(destination, result, hashChange: hashChange, info: info);
    });
    return result.toResult();
  }

  @override
  NavigationResult back({Object? info}) {
    if (!canGoBack) {
      return _earlyErrorResult(const FakeNavigationException('Cannot go back', 'InvalidStateError'));
    }
    return traverseTo(_entries[_currentEntryIndex - 1].key, info: info);
  }

  @override
  NavigationResult forward({Object? info}) {
    if (!canGoForward) {
      return _earlyErrorResult(const FakeNavigationException('Cannot go forward', 'InvalidStateError'));
    }
    return traverseTo(_entries[_currentEntryIndex + 1].key, info: info);
  }

  /// Equivalent to `history.go()`. It does not work exactly as Chrome does,
  /// which collapses certain traversals, such as repeated `back(); forward()`.
  void go(int direction) {
    final from = _prospectiveDestinations.isEmpty ? _currentEntryIndex : _prospectiveDestinations.last;
    final targetIndex = from + direction;
    if (targetIndex >= _entries.length || targetIndex < 0) return;
    _prospectiveDestinations.add(targetIndex);
    _runTraversal(() {
      // Check again that the destination is in the entries.
      if (targetIndex >= _entries.length) return;
      final entry = _entries[targetIndex];
      _traverse(_destinationOf(entry), _NavigationResult(),
          hashChange: _isHashChange(_currentUrl, parseUrlParts(entry.url)));
    });
  }

  FakeNavigationDestination _destinationOf(FakeNavigationHistoryEntry entry) => FakeNavigationDestination._(
        url: entry.url,
        state: entry.getState(),
        historyState: entry.getHistoryState(),
        key: entry.key,
        id: entry.id,
        index: entry.index,
        sameDocument: entry.sameDocument,
      );

  void _traverse(FakeNavigationDestination destination, _NavigationResult result,
      {required bool hashChange, Object? info}) {
    final event = _userAgentNavigate(destination, result,
        navigationType: NavigationType.traverse, hashChange: hashChange, info: info);
    if (event._proceedsWithoutInterception) _userAgentTraverse(event);
  }

  NavigationResult _performNonTraverseNavigation(
    FakeNavigationDestination destination, {
    required NavigationType navigationType,
    required bool hashChange,
    Object? info,
  }) {
    final result = _NavigationResult();
    final event = _userAgentNavigate(destination, result,
        navigationType: navigationType, hashChange: hashChange, info: info);
    if (event._proceedsWithoutInterception) _updateEntriesForSameDocumentNavigation(event);
    return result.toResult();
  }

  void _runTraversal(void Function() traversal) {
    if (_synchronousTraversals) {
      traversal();
      _traversalDone();
      return;
    }
    // Each traversal occupies a single timeout, so that the futures of a
    // traversal complete before the next one.
    _nextTraversal = _nextTraversal.then((_) {
      final completer = Completer<void>();
      Timer.run(() {
        completer.complete();
        traversal();
        _traversalDone();
      });
      return completer.future;
    });
  }

  void _traversalDone() {
    if (_prospectiveDestinations.isNotEmpty) _prospectiveDestinations.removeAt(0);
  }

  @override
  void Function() onNavigate(void Function(NavigateEvent event) listener, {bool once = false}) =>
      _navigate.add(listener, once: once);

  @override
  void Function() onNavigateSuccess(void Function() listener, {bool once = false}) =>
      _navigateSuccess.add((_) => listener(), once: once);

  @override
  void Function() onNavigateError(void Function(Object? error) listener, {bool once = false}) =>
      _navigateError.add(listener, once: once);

  @override
  void Function() onCurrentEntryChange(void Function(NavigationCurrentEntryChangeEvent event) listener,
          {bool once = false}) =>
      _currentEntryChange.add(listener, once: once);

  /// Listens to the `popstate` event of the fake window.
  void Function() onPopState(void Function(LocationChangeEvent event) listener) => _popState.add(listener);

  /// Listens to the `hashchange` event of the fake window.
  void Function() onHashChange(void Function(LocationChangeEvent event) listener) => _hashChange.add(listener);

  /// Removes the listeners.
  void dispose() {
    _navigate = _Listeners();
    _navigateSuccess = _Listeners();
    _navigateError = _Listeners();
    _currentEntryChange = _Listeners();
    _disposed = true;
  }

  bool isDisposed() => _disposed;

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#navigate-event-firing
  FakeNavigateEvent _userAgentNavigate(
    FakeNavigationDestination destination,
    _NavigationResult result, {
    required NavigationType navigationType,
    required bool hashChange,
    Object? info,
  }) {
    _canSetInitialEntry = false;
    if (_navigateEvent case final ongoing? when !ongoing.signal.aborted) {
      ongoing._abort(const FakeNavigationException('Navigation superseded by a new navigation.', 'AbortError'));
    }
    return FakeNavigateEvent._(this, destination, result, navigationType, hashChange, info).._dispatch();
  }

  /// https://html.spec.whatwg.org/multipage/browsing-the-web.html#apply-the-traverse-history-step
  void _userAgentTraverse(FakeNavigateEvent event) {
    final oldUrl = currentEntry.url;
    _updateEntriesForSameDocumentNavigation(event);
    final newUrl = currentEntry.url;
    _popState.dispatch(LocationChangeEvent('popstate', event.destination.getHistoryState(),
        hasUAVisualTransition: event.hasUAVisualTransition, oldUrl: oldUrl, newUrl: newUrl));
    if (event.hashChange) {
      _hashChange.dispatch(LocationChangeEvent('hashchange', null, oldUrl: oldUrl, newUrl: newUrl));
    }
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#update-the-navigation-api-entries-for-a-same-document-navigation
  void _updateEntriesForSameDocumentNavigation(FakeNavigateEvent event) {
    final destination = event.destination;
    final navigationType = event.navigationType;
    final oldEntry = currentEntry;
    final disposedEntries = <FakeNavigationHistoryEntry>[];
    switch (navigationType) {
      case NavigationType.traverse:
        if (destination.index == -1) throw StateError('unexpected current entry index');
        _currentEntryIndex = destination.index;
      case NavigationType.push:
        _currentEntryIndex++;
        _prospectiveDestinations = [];
        disposedEntries.addAll(_entries.getRange(_currentEntryIndex, _entries.length));
        _entries.removeRange(_currentEntryIndex, _entries.length);
        _entries.add(_createEntry(destination, '${_nextKey++}'));
      case NavigationType.replace:
        disposedEntries.add(oldEntry);
        _entries[_currentEntryIndex] = _createEntry(destination, oldEntry.key);
      case NavigationType.reload:
        oldEntry._state = destination.getState();
    }
    event._result.commit(currentEntry);
    _currentEntryChange.dispatch(_EntryChangeEvent(oldEntry, navigationType));
    for (final entry in disposedEntries) {
      entry._dispose();
    }
  }

  FakeNavigationHistoryEntry _createEntry(FakeNavigationDestination destination, String key) =>
      FakeNavigationHistoryEntry._(
        destination.url,
        id: '${_nextId++}',
        key: key,
        index: _currentEntryIndex,
        sameDocument: true,
        state: destination.getState(),
        historyState: destination.getHistoryState(),
      );

  FakeNavigationHistoryEntry? _findEntry(String key) {
    for (final entry in _entries) {
      if (entry.key == key) return entry;
    }
    return null;
  }

  @override
  void updateCurrentEntry({required Object? state}) {
    final current = currentEntry;
    current._state = _cloneState(state);
    _currentEntryChange.dispatch(_EntryChangeEvent(current, null));
  }

  @override
  NavigationResult reload({Object? state = navigationUnset, Object? info}) {
    final current = currentEntry;
    return _performNonTraverseNavigation(
      FakeNavigationDestination._(
        url: current.url,
        state: identical(state, navigationUnset) ? current.getState() : state,
        historyState: current.getHistoryState(),
        sameDocument: current.sameDocument,
      ),
      navigationType: NavigationType.reload,
      hashChange: false,
      info: info,
    );
  }
}

/// Fake equivalent of `NavigationHistoryEntry`.
class FakeNavigationHistoryEntry extends NavigationHistoryEntry {
  FakeNavigationHistoryEntry._(
    this.url, {
    required this.id,
    required this.key,
    required this.index,
    required this.sameDocument,
    required Object? state,
    required Object? historyState,
  })  : _state = state,
        _historyState = historyState;

  @override
  final String url;
  @override
  final String id;
  @override
  final String key;
  @override
  final int index;
  @override
  final bool sameDocument;

  Object? _state;
  final Object? _historyState;
  _Listeners<void> _onDispose = _Listeners();

  @override
  Object? getState() => _cloneState(_state);

  /// The state of the History API.
  Object? getHistoryState() => _cloneState(_historyState);

  @override
  void Function() onDispose(void Function() listener) => _onDispose.add((_) => listener());

  void _dispose() {
    _onDispose.dispatch(null);
    _onDispose = _Listeners();
  }

  @override
  String toString() => 'FakeNavigationHistoryEntry(url: $url, key: $key, id: $id, index: $index)';
}

/// Fake equivalent of `NavigationDestination`.
class FakeNavigationDestination extends NavigationDestination {
  FakeNavigationDestination._({
    required this.url,
    required this.sameDocument,
    Object? state,
    Object? historyState,
    this.key = '',
    this.id = '',
    this.index = -1,
  })  : _state = state,
        _historyState = historyState;

  @override
  String url;
  @override
  final bool sameDocument;
  @override
  final String key;
  @override
  final String id;
  @override
  final int index;

  Object? _state;
  final Object? _historyState;

  @override
  Object? getState() => _state;

  /// The state of the History API.
  Object? getHistoryState() => _historyState;
}

class _EntryChangeEvent extends NavigationCurrentEntryChangeEvent {
  _EntryChangeEvent(this.from, this.navigationType);

  @override
  final FakeNavigationHistoryEntry from;
  @override
  final NavigationType? navigationType;
}

enum _InterceptionState { none, intercepted, committed, scrolled, finished }

/// Fake equivalent of `NavigateEvent`.
class FakeNavigateEvent extends NavigateEvent implements NavigationPrecommitController {
  FakeNavigateEvent._(this._navigation, this.destination, this._result, this._navigationType, this.hashChange, this._info);

  final FakeNavigation _navigation;
  final _NavigationResult _result;
  final ResourceAbortController _abortController = ResourceAbortController();
  final List<FutureOr<void> Function(NavigationPrecommitController)> _precommitHandlers = [];
  final List<FutureOr<void> Function()> _handlers = [];
  _InterceptionState _interceptionState = _InterceptionState.none;
  bool _defaultPrevented = false;
  NavigationResetBehavior? _scrollBehavior;
  NavigationType _navigationType;
  Object? _info;

  @override
  final FakeNavigationDestination destination;
  @override
  final bool hashChange;

  @override
  NavigationType get navigationType => _navigationType;

  @override
  Object? get info => _info;

  @override
  bool get canIntercept => true;

  @override
  bool get cancelable => true;

  /// Always false: the fake navigations are started by code.
  @override
  bool get userInitiated => false;

  /// Can be set by tests.
  @override
  bool hasUAVisualTransition = false;

  @override
  String? get downloadRequest => null;

  @override
  Object? get sourceElement => null;

  @override
  ResourceAbortSignal get signal => _abortController.signal;

  @override
  void preventDefault() => _defaultPrevented = true;

  /// Whether the caller has to update the entries: nothing intercepted or
  /// prevented the navigation.
  bool get _proceedsWithoutInterception =>
      _interceptionState == _InterceptionState.none && !signal.aborted;

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#dom-navigateevent-intercept
  @override
  void intercept([NavigationInterceptOptions options = const NavigationInterceptOptions()]) {
    _interceptionState = _InterceptionState.intercepted;
    if (options.precommitHandler case final handler?) _precommitHandlers.add(handler);
    if (options.handler case final handler?) _handlers.add(handler);
    _scrollBehavior = options.scroll ?? _scrollBehavior;
    // The fake does not reset the focus, so `focusReset` has no effect.
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#dom-navigateevent-scroll
  @override
  void scroll() {
    if (_interceptionState != _InterceptionState.committed) {
      throw const FakeNavigationException(
          "Failed to execute 'scroll' on 'NavigateEvent': scroll() must be called after commit() and "
          'interception options must specify manual scroll.',
          'InvalidStateError');
    }
    _interceptionState = _InterceptionState.scrolled;
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#dom-navigationprecommitcontroller-redirect
  @override
  void redirect(
    String url, {
    Object? state = navigationUnset,
    Object? info = navigationUnset,
    NavigationHistoryBehavior history = NavigationHistoryBehavior.auto,
  }) {
    if (_interceptionState != _InterceptionState.intercepted) {
      throw const FakeNavigationException(
          "cannot redirect when event is not in 'intercepted' state", 'InvalidStateError');
    }
    if (_navigationType != NavigationType.push && _navigationType != NavigationType.replace) {
      throw const FakeNavigationException(
          "cannot redirect when navigationType is not 'push' or 'replace'", 'InvalidStateError');
    }
    final destinationUrl = parseUrlParts(url, base: _navigation._currentUrl);
    switch (history) {
      case NavigationHistoryBehavior.auto:
        break;
      case NavigationHistoryBehavior.push:
        _navigationType = NavigationType.push;
      case NavigationHistoryBehavior.replace:
        _navigationType = NavigationType.replace;
    }
    if (!identical(state, navigationUnset)) destination._state = state;
    destination.url = destinationUrl.href;
    if (!identical(info, navigationUnset)) _info = info;
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#dom-navigationprecommitcontroller-addhandler
  @override
  void addHandler(FutureOr<void> Function() handler) {
    if (_interceptionState != _InterceptionState.intercepted) {
      throw const FakeNavigationException(
          "cannot addHandler when event is not in 'intercepted' state", 'InvalidStateError');
    }
    _handlers.add(handler);
  }

  void _dispatch() {
    _navigation._navigateEvent = this;
    _navigation._navigate.dispatch(this);
    if (_interceptionState == _InterceptionState.intercepted) {
      _navigation._transition = _Transition(_navigation.currentEntry, navigationType);
    }
    if (_defaultPrevented) {
      if (!signal.aborted) {
        _abort(const FakeNavigationException('Navigation prevented by event.preventDefault()', 'AbortError'));
      }
    } else if (_precommitHandlers.isEmpty) {
      _commit();
    } else {
      Future.wait([for (final handler in _precommitHandlers) ..._run(() => handler(this))], eagerError: true)
          .then((_) => _commit())
          .catchError(_handlerFailed);
    }
  }

  /// The future of a handler, if it returned one or threw.
  static List<Future<void>> _run(FutureOr<void> Function() handler) {
    try {
      final result = handler();
      return [if (result is Future<void>) result];
    } catch (e, st) {
      return [Future<void>.error(e, st)];
    }
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#process-navigate-event-handler-failure
  void _handlerFailed(Object reason) {
    if (signal.aborted) return;
    if (!identical(this, _navigation._navigateEvent)) {
      throw StateError('Event is no longer the current navigation event');
    }
    if (_interceptionState != _InterceptionState.intercepted) _finish(didFulfill: false);
    _abort(reason);
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#commit-a-navigate-event
  void _commit() {
    // Superseded while the precommit handlers were running.
    if (signal.aborted) return;
    if (_interceptionState != _InterceptionState.none) {
      _interceptionState = _InterceptionState.committed;
      if (navigationType == NavigationType.traverse) {
        _navigation._userAgentTraverse(this);
      } else {
        _navigation._updateEntriesForSameDocumentNavigation(this);
      }
    }
    _navigation._transition?.commit();
    Future.wait([for (final handler in _handlers) ..._run(handler), _result.committed], eagerError: true).then<void>((_) {
      if (!identical(this, _navigation._navigateEvent)) {
        _result.finishWithError(
            const FakeNavigationException('Navigation superseded before handler completion', 'AbortError'),
            StackTrace.current);
        return;
      }
      _navigation._navigateEvent = null;
      _finish(didFulfill: true);
      _result.finish();
      _navigation._navigateSuccess.dispatch(null);
      _navigation._transition?.finish();
      _navigation._transition = null;
    }).catchError(_handlerFailed);
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#navigateevent-finish
  void _finish({required bool didFulfill}) {
    if (_interceptionState == _InterceptionState.finished) {
      throw StateError('Attempting to finish navigation event that was already finished');
    }
    if (_interceptionState == _InterceptionState.none) return;
    if (didFulfill &&
        _interceptionState == _InterceptionState.committed &&
        _scrollBehavior != NavigationResetBehavior.manual) {
      scroll();
    }
    _interceptionState = _InterceptionState.finished;
  }

  /// https://html.spec.whatwg.org/multipage/nav-history-apis.html#abort-a-navigateevent
  void _abort(Object reason) {
    final stackTrace = StackTrace.current;
    final transition = _navigation._transition;
    _abortController.abort(reason);
    _navigation._navigateEvent = null;
    _result.finishWithError(reason, stackTrace);
    _navigation._navigateError.dispatch(reason);
    transition?.fail(reason, stackTrace);
    _navigation._transition = null;
  }
}

class _Transition extends PlatformNavigationTransition {
  _Transition(this.from, this.navigationType) {
    _committed.future.ignore();
    _finished.future.ignore();
  }

  final Completer<void> _committed = Completer<void>();
  final Completer<void> _finished = Completer<void>();

  @override
  final NavigationHistoryEntry from;
  @override
  final NavigationType navigationType;

  @override
  Future<void> get committed => _committed.future;

  @override
  Future<void> get finished => _finished.future;

  void commit() {
    if (!_committed.isCompleted) _committed.complete();
  }

  void finish() {
    if (!_finished.isCompleted) _finished.complete();
  }

  void fail(Object reason, StackTrace stackTrace) {
    if (!_committed.isCompleted) _committed.completeError(reason, stackTrace);
    if (!_finished.isCompleted) _finished.completeError(reason, stackTrace);
  }
}

/// The result of a navigation (the spec's "API method tracker").
class _NavigationResult {
  _NavigationResult() {
    _committed.future.ignore();
    _finished.future.ignore();
  }

  final Completer<NavigationHistoryEntry> _committed = Completer<NavigationHistoryEntry>();
  final Completer<NavigationHistoryEntry> _finished = Completer<NavigationHistoryEntry>();
  NavigationHistoryEntry? _committedTo;

  Future<NavigationHistoryEntry> get committed => _committed.future;

  NavigationResult toResult() =>
      NavigationResult(committed: () => _committed.future, finished: () => _finished.future);

  void commit(NavigationHistoryEntry entry) {
    _committedTo = entry;
    if (!_committed.isCompleted) _committed.complete(entry);
  }

  void finish() {
    final entry = _committedTo;
    if (entry == null) {
      throw StateError('NavigateEvent should have been committed before resolving finished promise.');
    }
    if (!_finished.isCompleted) _finished.complete(entry);
  }

  void finishWithError(Object reason, StackTrace stackTrace) {
    if (!_committed.isCompleted) _committed.completeError(reason, stackTrace);
    if (!_finished.isCompleted) _finished.completeError(reason, stackTrace);
  }
}

bool _isHashChange(UrlParts from, UrlParts to) =>
    to.hash != from.hash && to.hostname == from.hostname && to.pathname == from.pathname && to.search == from.search;

/// Budget structured clone of states.
Object? _cloneState(Object? state) => state == null ? null : jsonDecode(jsonEncode(state));

NavigationResult _earlyErrorResult(FakeNavigationException error) {
  final result = _NavigationResult()..finishWithError(error, StackTrace.current);
  return result.toResult();
}
