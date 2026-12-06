// A recording [PlatformLocation] for the router tests (the mockito mocks of
// the ngrouter tests).
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';

/// A `pushState` / `replaceState` call.
class StateCall {
  StateCall(this.state, this.title, this.url);

  final Object? state;
  final String title;
  final String? url;

  @override
  bool operator ==(Object other) =>
      other is StateCall && other.state == state && other.title == title && other.url == url;

  @override
  int get hashCode => Object.hash(state, title, url);

  @override
  String toString() => 'StateCall($state, $title, $url)';
}

/// Records the history calls; [pathname], [search] and [hash] are settable.
class FakePlatformLocation implements PlatformLocation {
  @override
  String pathname = '';
  @override
  String search = '';
  @override
  String hash = '';
  String? baseHref;

  final pushStateCalls = <StateCall>[];
  final replaceStateCalls = <StateCall>[];
  final popStateListeners = <void Function(LocationChangeEvent)>[];
  final hashChangeListeners = <void Function(LocationChangeEvent)>[];
  var backCalls = 0;
  var forwardCalls = 0;

  @override
  String? getBaseHrefFromDOM() => baseHref;

  @override
  void onPopState(void Function(LocationChangeEvent event) fn) => popStateListeners.add(fn);

  @override
  void onHashChange(void Function(LocationChangeEvent event) fn) => hashChangeListeners.add(fn);

  @override
  void pushState(Object? state, String title, String? url) => pushStateCalls.add(StateCall(state, title, url));

  @override
  void replaceState(Object? state, String title, String? url) => replaceStateCalls.add(StateCall(state, title, url));

  @override
  void back() => backCalls++;

  @override
  void forward() => forwardCalls++;
}
