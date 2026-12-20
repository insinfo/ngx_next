// The browser's Navigation API (`window.navigation`) as a
// [PlatformNavigation]. Browser-only library. package:web 1.1 has no
// bindings for this API, so the ones used are declared here.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/resource/resource.dart' show ResourceAbortController, ResourceAbortSignal;
import '../util/js_values.dart';
import 'platform_navigation.dart';

extension type _Navigation._(JSObject _) implements web.EventTarget {
  external JSArray<_Entry> entries();
  external _Entry? get currentEntry;
  external void updateCurrentEntry(JSObject options);
  external _Transition? get transition;
  external bool get canGoBack;
  external bool get canGoForward;
  external _Result navigate(String url, JSObject options);
  external _Result reload(JSObject options);
  external _Result traverseTo(String key, JSObject options);
  external _Result back(JSObject options);
  external _Result forward(JSObject options);
}

extension type _Result._(JSObject _) implements JSObject {
  external JSPromise<_Entry> get committed;
  external JSPromise<_Entry> get finished;
}

extension type _Entry._(JSObject _) implements web.EventTarget {
  external String? get url;
  external String get key;
  external String get id;
  external int get index;
  external bool get sameDocument;
  external JSAny? getState();
}

extension type _Transition._(JSObject _) implements JSObject {
  external String get navigationType;
  external _Entry get from;
  external JSPromise<JSAny?>? get committed;
  external JSPromise<JSAny?> get finished;
}

extension type _Destination._(JSObject _) implements JSObject {
  external String get url;
  external String get key;
  external String get id;
  external int get index;
  external bool get sameDocument;
  external JSAny? getState();
}

extension type _NavigateEvent._(JSObject _) implements web.Event {
  external String get navigationType;
  external _Destination get destination;
  external bool get canIntercept;
  external bool get userInitiated;
  external bool get hashChange;
  external web.AbortSignal get signal;
  external String? get downloadRequest;
  external JSAny? get info;
  external bool? get hasUAVisualTransition;
  external JSObject? get sourceElement;
  external void intercept(JSObject options);
  external void scroll();
}

extension type _PrecommitController._(JSObject _) implements JSObject {
  external void redirect(String url, JSObject options);
  external void addHandler(JSFunction handler);
}

extension type _EntryChangeEvent._(JSObject _) implements web.Event {
  external String? get navigationType;
  external _Entry get from;
}

/// Whether the browser supports `precommitHandler`.
bool browserSupportsPrecommitHandler() => globalContext.has('NavigationPrecommitController');

NavigationType _typeOf(String type) => NavigationType.values.byName(type);

String _behaviorName(NavigationResetBehavior behavior) => switch (behavior) {
      NavigationResetBehavior.manual => 'manual',
      NavigationResetBehavior.afterTransition => 'after-transition',
    };

/// `info` is not serialized: Dart objects are passed in a box, so that they
/// come back as the same object.
JSAny? _infoToJs(Object? info) => switch (info) {
      null || bool() || num() || String() => info.jsify(),
      _ => info.toJSBox,
    };

Object? _infoToDart(JSAny? info) {
  if (info != null && info.isA<JSBoxedDartObject>()) {
    try {
      return (info as JSBoxedDartObject).toDart;
    } catch (_) {
      // Boxed by another Dart program of the page.
      return null;
    }
  }
  return dartOf(info);
}

JSObject _options({
  Object? state = navigationUnset,
  Object? info = navigationUnset,
  NavigationHistoryBehavior? history,
}) {
  final options = JSObject();
  if (!identical(state, navigationUnset)) options['state'] = state.jsify();
  if (!identical(info, navigationUnset)) options['info'] = _infoToJs(info);
  if (history != null) options['history'] = history.name.toJS;
  return options;
}

// The browser calls back in the root zone: callbacks are bound to the zone they
// were given in, as with Zone.js. The errors of a future do not reach listeners
// of another error zone, so handlers would fail as unhandled errors otherwise.

void Function() _listen<E extends web.Event>(
    web.EventTarget target, String type, void Function(E event) listener, bool once) {
  final jsListener = Zone.current.bindUnaryCallbackGuarded<E>(listener).toJS;
  target.addEventListener(type, jsListener, web.AddEventListenerOptions(once: once));
  return () => target.removeEventListener(type, jsListener);
}

JSFunction _handlerToJs(FutureOr<void> Function() handler) =>
    Zone.current.bindCallback<JSAny?>(() => _resultToJs(handler())).toJS;

/// What a handler returned, as the promise the browser waits for. Its errors
/// are reported by the `navigateerror` event, not as unhandled rejections.
JSAny? _resultToJs(FutureOr<void> result) {
  if (result is! Future<void>) return null;
  final promise = result.toJS;
  promise.callMethod<JSAny?>('catch'.toJS, _ignoreRejection);
  return promise;
}

final JSFunction _ignoreRejection = ((JSAny? _) {}).toJS;

/// The browser's `window.navigation`.
class BrowserPlatformNavigation extends PlatformNavigation {
  BrowserPlatformNavigation([web.Window? window]) : _navigation = _of(window ?? web.window);

  final _Navigation _navigation;

  static _Navigation _of(web.Window window) {
    final navigation = (window as JSObject)['navigation'];
    if (navigation == null) {
      throw UnsupportedError('This browser does not support the Navigation API (window.navigation).');
    }
    return navigation as _Navigation;
  }

  static NavigationResult _result(_Result result) => NavigationResult(
        committed: () => result.committed.toDart.then(_BrowserHistoryEntry.new),
        finished: () => result.finished.toDart.then(_BrowserHistoryEntry.new),
      );

  @override
  List<NavigationHistoryEntry> entries() =>
      [for (final entry in _navigation.entries().toDart) _BrowserHistoryEntry(entry)];

  @override
  NavigationHistoryEntry? get currentEntry => switch (_navigation.currentEntry) {
        final entry? => _BrowserHistoryEntry(entry),
        null => null,
      };

  @override
  void updateCurrentEntry({required Object? state}) => _navigation.updateCurrentEntry(_options(state: state));

  @override
  PlatformNavigationTransition? get transition => switch (_navigation.transition) {
        final transition? => _BrowserTransition(transition),
        null => null,
      };

  @override
  bool get canGoBack => _navigation.canGoBack;

  @override
  bool get canGoForward => _navigation.canGoForward;

  @override
  NavigationResult navigate(
    String url, {
    Object? state,
    Object? info,
    NavigationHistoryBehavior history = NavigationHistoryBehavior.auto,
  }) =>
      _result(_navigation.navigate(url, _options(state: state, info: info, history: history)));

  @override
  NavigationResult reload({Object? state = navigationUnset, Object? info}) =>
      _result(_navigation.reload(_options(state: state, info: info)));

  @override
  NavigationResult traverseTo(String key, {Object? info}) =>
      _result(_navigation.traverseTo(key, _options(info: info)));

  @override
  NavigationResult back({Object? info}) => _result(_navigation.back(_options(info: info)));

  @override
  NavigationResult forward({Object? info}) => _result(_navigation.forward(_options(info: info)));

  @override
  void Function() onNavigate(void Function(NavigateEvent event) listener, {bool once = false}) =>
      _listen<_NavigateEvent>(_navigation, 'navigate', (event) => listener(_BrowserNavigateEvent(event)), once);

  @override
  void Function() onNavigateSuccess(void Function() listener, {bool once = false}) =>
      _listen<web.Event>(_navigation, 'navigatesuccess', (_) => listener(), once);

  @override
  void Function() onNavigateError(void Function(Object? error) listener, {bool once = false}) =>
      _listen<web.Event>(
          _navigation, 'navigateerror', (event) => listener(dartOf((event as JSObject)['error'])), once);

  @override
  void Function() onCurrentEntryChange(void Function(NavigationCurrentEntryChangeEvent event) listener,
          {bool once = false}) =>
      _listen<_EntryChangeEvent>(
          _navigation, 'currententrychange', (event) => listener(_BrowserEntryChangeEvent(event)), once);
}

class _BrowserHistoryEntry extends NavigationHistoryEntry {
  _BrowserHistoryEntry(this._entry);

  final _Entry _entry;

  @override
  String? get url => _entry.url;

  @override
  String get key => _entry.key;

  @override
  String get id => _entry.id;

  @override
  int get index => _entry.index;

  @override
  bool get sameDocument => _entry.sameDocument;

  @override
  Object? getState() => dartOf(_entry.getState());

  @override
  void Function() onDispose(void Function() listener) =>
      _listen<web.Event>(_entry, 'dispose', (_) => listener(), false);

  @override
  bool operator ==(Object other) => other is _BrowserHistoryEntry && other._entry.strictEquals(_entry).toDart;

  @override
  int get hashCode => id.hashCode;
}

class _BrowserTransition extends PlatformNavigationTransition {
  _BrowserTransition(this._transition);

  final _Transition _transition;

  @override
  NavigationType get navigationType => _typeOf(_transition.navigationType);

  @override
  NavigationHistoryEntry get from => _BrowserHistoryEntry(_transition.from);

  @override
  late final Future<void>? committed = _transition.committed?.toDart;

  @override
  late final Future<void> finished = _transition.finished.toDart;
}

class _BrowserDestination extends NavigationDestination {
  _BrowserDestination(this._destination);

  final _Destination _destination;

  @override
  String get url => _destination.url;

  @override
  String get key => _destination.key;

  @override
  String get id => _destination.id;

  @override
  int get index => _destination.index;

  @override
  bool get sameDocument => _destination.sameDocument;

  @override
  Object? getState() => dartOf(_destination.getState());
}

class _BrowserEntryChangeEvent extends NavigationCurrentEntryChangeEvent {
  _BrowserEntryChangeEvent(this._event);

  final _EntryChangeEvent _event;

  @override
  NavigationType? get navigationType => switch (_event.navigationType) {
        final type? => _typeOf(type),
        null => null,
      };

  @override
  NavigationHistoryEntry get from => _BrowserHistoryEntry(_event.from);
}

class _BrowserPrecommitController extends NavigationPrecommitController {
  _BrowserPrecommitController(this._controller);

  final _PrecommitController _controller;

  @override
  void redirect(
    String url, {
    Object? state = navigationUnset,
    Object? info = navigationUnset,
    NavigationHistoryBehavior history = NavigationHistoryBehavior.auto,
  }) =>
      _controller.redirect(url, _options(state: state, info: info, history: history));

  @override
  void addHandler(FutureOr<void> Function() handler) => _controller.addHandler(_handlerToJs(handler));
}

class _BrowserNavigateEvent extends NavigateEvent {
  _BrowserNavigateEvent(this._event);

  final _NavigateEvent _event;

  @override
  NavigationType get navigationType => _typeOf(_event.navigationType);

  @override
  NavigationDestination get destination => _BrowserDestination(_event.destination);

  @override
  bool get canIntercept => _event.canIntercept;

  @override
  bool get cancelable => _event.cancelable;

  @override
  bool get userInitiated => _event.userInitiated;

  @override
  bool get hashChange => _event.hashChange;

  @override
  late final ResourceAbortSignal signal = _createSignal();

  ResourceAbortSignal _createSignal() {
    final controller = ResourceAbortController();
    final signal = _event.signal;
    void abort() => controller.abort(signal.reason.dartify() ?? 'AbortError');
    if (signal.aborted) {
      abort();
    } else {
      _listen<web.Event>(signal, 'abort', (_) => abort(), true);
    }
    return controller.signal;
  }

  @override
  String? get downloadRequest => _event.downloadRequest;

  @override
  Object? get info => _infoToDart(_event.info);

  @override
  bool get hasUAVisualTransition => _event.hasUAVisualTransition ?? false;

  @override
  Object? get sourceElement => _event.sourceElement;

  @override
  void intercept([NavigationInterceptOptions options = const NavigationInterceptOptions()]) {
    final jsOptions = JSObject();
    if (options.precommitHandler case final handler?) {
      jsOptions['precommitHandler'] =
          Zone.current.bindUnaryCallback<JSAny?, _PrecommitController>(
              (controller) => _resultToJs(handler(_BrowserPrecommitController(controller)))).toJS;
    }
    if (options.handler case final handler?) jsOptions['handler'] = _handlerToJs(handler);
    if (options.focusReset case final behavior?) jsOptions['focusReset'] = _behaviorName(behavior).toJS;
    if (options.scroll case final behavior?) jsOptions['scroll'] = _behaviorName(behavior).toJS;
    _event.intercept(jsOptions);
  }

  @override
  void scroll() => _event.scroll();

  @override
  void preventDefault() => _event.preventDefault();
}
