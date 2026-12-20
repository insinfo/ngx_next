// Port of
// angular/packages/common/src/location/navigation_adapter_for_location.ts.
import '../../core/di/injector.dart';
import '../location/location.dart';
import '../location/location_strategy.dart';
import '../location/util.dart' as util;
import 'platform_navigation.dart';

/// A [Location] that uses the Navigation API (Angular's
/// `ɵNavigationAdapterForLocation`).
///
/// [go] and [replaceState] call `navigation.navigate()`, to have a single
/// source of truth for the navigation state: the states of the Navigation API
/// and of the History API are separate.
class NavigationAdapterForLocation extends Location {
  NavigationAdapterForLocation() : super(inject<LocationStrategy>(LocationStrategy)) {
    final remove = _navigation.onCurrentEntryChange((_) => notifyUrlChangeListeners(path(true), getState()));
    inject<DestroyRef>(DestroyRef).onDestroy(remove);
  }

  final PlatformNavigation _navigation = inject<PlatformNavigation>(PlatformNavigation);

  @override
  Object? getState() => _navigation.currentEntry?.getState();

  @override
  void replaceState(String path, [String query = '', Object? state]) =>
      _navigate(path, query, state, NavigationHistoryBehavior.replace);

  @override
  void go(String path, [String query = '', Object? state]) =>
      _navigate(path, query, state, NavigationHistoryBehavior.push);

  void _navigate(String path, String query, Object? state, NavigationHistoryBehavior history) =>
      _navigation.navigate(prepareExternalUrl(path + util.normalizeQueryParams(query)),
          state: state, history: history);

  // These differ from the History API in how they traverse the joint session
  // history:
  // https://github.com/WICG/navigation-api?tab=readme-ov-file#correspondence-with-the-joint-session-history
  @override
  void back() => _navigation.back();

  @override
  void forward() => _navigation.forward();

  @override
  void Function() onUrlChange(void Function(String url, Object? state) fn) => addUrlChangeListener(fn);
}
