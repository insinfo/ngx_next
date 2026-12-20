// Port of angular/packages/common/src/navigation/platform_navigation.ts and
// of the types of angular/packages/core/primitives/dom-navigation
// (platform-neutral part; the browser implementation lives in
// browser_platform_navigation.dart).
// ignore_for_file: constant_identifier_names
import 'dart:async';

import '../../core/di/injector.dart';
import '../../core/resource/resource.dart' show ResourceAbortSignal;
import 'platform_defaults_vm.dart' if (dart.library.js_interop) 'platform_defaults_web.dart';

/// Whether the platform supports
/// [NavigationInterceptOptions.precommitHandler] (Angular's
/// `PRECOMMIT_HANDLER_SUPPORTED`).
const InjectionToken<bool> PRECOMMIT_HANDLER_SUPPORTED =
    InjectionToken<bool>('PRECOMMIT_HANDLER_SUPPORTED', factory: defaultPrecommitHandlerSupported);

/// The kind of a navigation.
enum NavigationType { push, replace, reload, traverse }

/// How [PlatformNavigation.navigate] changes the history. [auto] pushes an
/// entry, unless the URL is the current one.
enum NavigationHistoryBehavior { auto, push, replace }

/// Whether the browser restores the scroll position and resets the focus
/// after a navigation (Angular's `NavigationBehaviorOptions.scroll` and
/// `focusReset`).
enum NavigationResetBehavior { manual, afterTransition }

/// The absence of an optional value, where it differs from null.
const Object navigationUnset = _Unset();

class _Unset {
  const _Unset();
}

/// The futures of a navigation. Both complete with the entry of the
/// navigation, or with the error that stopped it.
class NavigationResult {
  NavigationResult({
    required Future<NavigationHistoryEntry> Function() committed,
    required Future<NavigationHistoryEntry> Function() finished,
  })  : _committed = committed,
        _finished = finished;

  final Future<NavigationHistoryEntry> Function() _committed;
  final Future<NavigationHistoryEntry> Function() _finished;

  /// Completes when the URL has changed.
  late final Future<NavigationHistoryEntry> committed = _committed();

  /// Completes when the handlers of the navigation have completed.
  late final Future<NavigationHistoryEntry> finished = _finished();

  /// Does not report the errors of the navigation, such as being aborted by
  /// another one.
  void ignore() {
    committed.ignore();
    finished.ignore();
  }
}

/// An entry of the session history.
abstract class NavigationHistoryEntry {
  /// The URL (null when the document hides it).
  String? get url;

  /// Identifies the position in the history: kept when the entry is
  /// replaced.
  String get key;

  /// Identifies the entry: changes when the entry is replaced.
  String get id;

  /// The position in [PlatformNavigation.entries], or -1.
  int get index;
  bool get sameDocument;

  /// A copy of the state given to the Navigation API. It is not the state of
  /// the History API.
  Object? getState();

  /// Calls [listener] when the entry leaves the history. Returns a function
  /// that removes the listener.
  void Function() onDispose(void Function() listener);
}

/// The destination of a [NavigateEvent].
abstract class NavigationDestination {
  String get url;

  /// Empty unless the navigation is a traversal.
  String get key;

  /// Empty unless the navigation is a traversal.
  String get id;

  /// -1 unless the navigation is a traversal.
  int get index;
  bool get sameDocument;
  Object? getState();
}

/// The ongoing navigation (`navigation.transition`).
abstract class PlatformNavigationTransition {
  NavigationType get navigationType;

  /// The entry the navigation started from.
  NavigationHistoryEntry get from;

  /// Completes when the URL has changed. Null in browsers without it.
  Future<void>? get committed;
  Future<void> get finished;
}

/// Given to [NavigationInterceptOptions.precommitHandler].
abstract class NavigationPrecommitController {
  /// Changes the destination of a push or replace navigation. [state] and
  /// [info] are kept when omitted.
  void redirect(
    String url, {
    Object? state = navigationUnset,
    Object? info = navigationUnset,
    NavigationHistoryBehavior history = NavigationHistoryBehavior.auto,
  });

  /// Adds a handler that runs after the URL has changed.
  void addHandler(FutureOr<void> Function() handler);
}

/// The options of [NavigateEvent.intercept].
class NavigationInterceptOptions {
  const NavigationInterceptOptions({this.precommitHandler, this.handler, this.focusReset, this.scroll});

  /// Runs before the URL changes, which waits for the returned future.
  final FutureOr<void> Function(NavigationPrecommitController controller)? precommitHandler;

  /// Runs after the URL has changed. The navigation finishes when the
  /// returned future completes.
  final FutureOr<void> Function()? handler;
  final NavigationResetBehavior? focusReset;
  final NavigationResetBehavior? scroll;
}

/// Dispatched when a navigation starts.
abstract class NavigateEvent {
  NavigationType get navigationType;
  NavigationDestination get destination;
  bool get canIntercept;
  bool get cancelable;
  bool get userInitiated;
  bool get hashChange;

  /// Aborted when the navigation is canceled.
  ResourceAbortSignal get signal;

  /// The file name requested by a `download` link, or null.
  String? get downloadRequest;

  /// The `info` given to the method that started the navigation.
  Object? get info;
  bool get hasUAVisualTransition;

  /// The element that started the navigation, if any.
  Object? get sourceElement;

  /// Turns the navigation into a same-document one.
  void intercept([NavigationInterceptOptions options]);

  /// Scrolls now instead of when the navigation finishes.
  void scroll();
  void preventDefault();
}

/// Dispatched when [PlatformNavigation.currentEntry] changes.
abstract class NavigationCurrentEntryChangeEvent {
  /// Null when [PlatformNavigation.updateCurrentEntry] changed the state.
  NavigationType? get navigationType;
  NavigationHistoryEntry get from;
}

/// Wraps the platform's Navigation API (Angular's `PlatformNavigation`),
/// which allows server-specific and test implementations.
///
/// Browser support is limited: in the browser, reading it without support
/// throws an [UnsupportedError]. `withExperimentalPlatformNavigation()` of the
/// router provides it, and [providePlatformNavigation] does so without the
/// router. (Angular provides it in the platform; here nothing provides it by
/// default, so that applications that do not use it do not contain it.)
///
/// The events are listened to with the `on*` methods, which return a function
/// that removes the listener.
///
/// @experimental
abstract class PlatformNavigation {
  List<NavigationHistoryEntry> entries();
  NavigationHistoryEntry? get currentEntry;

  /// Replaces the state of [currentEntry] without a navigation.
  void updateCurrentEntry({required Object? state});
  PlatformNavigationTransition? get transition;
  bool get canGoBack;
  bool get canGoForward;
  NavigationResult navigate(
    String url, {
    Object? state,
    Object? info,
    NavigationHistoryBehavior history = NavigationHistoryBehavior.auto,
  });

  /// [state] is kept when omitted.
  NavigationResult reload({Object? state = navigationUnset, Object? info});
  NavigationResult traverseTo(String key, {Object? info});
  NavigationResult back({Object? info});
  NavigationResult forward({Object? info});

  void Function() onNavigate(void Function(NavigateEvent event) listener, {bool once = false});
  void Function() onNavigateSuccess(void Function() listener, {bool once = false});
  void Function() onNavigateError(void Function(Object? error) listener, {bool once = false});
  void Function() onCurrentEntryChange(void Function(NavigationCurrentEntryChangeEvent event) listener,
      {bool once = false});
}

/// Provides the platform's [PlatformNavigation], in the platform injector.
List<Object> providePlatformNavigation() {
  registerPlatformNavigation();
  return const [];
}

bool _registered = false;

/// Registers [PlatformNavigation] as a service of the platform injector.
void registerPlatformNavigation() {
  if (_registered) return;
  _registered = true;
  registerInjectable(const InjectableDef<PlatformNavigation>(
      token: PlatformNavigation, factory: createDefaultPlatformNavigation, providedIn: 'platform'));
}
