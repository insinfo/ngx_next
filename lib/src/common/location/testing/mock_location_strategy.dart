// Port of angular/packages/common/testing/src/mock_location_strategy.ts.
import '../location_strategy.dart';
import '../platform_location.dart';
import '../subject.dart';

/// A mock implementation of [LocationStrategy] that allows tests to fire
/// simulated location events (Angular's `MockLocationStrategy`).
class MockLocationStrategy extends LocationStrategy {
  MockLocationStrategy();

  String internalBaseHref = '/';
  String internalPath = '/';
  String internalTitle = '';
  List<String> urlChanges = <String>[];
  final Subject<LocationChangeEvent> _subject = Subject<LocationChangeEvent>();
  final List<Object?> _stateChanges = <Object?>[];

  /// Simulates a `popstate` to [url].
  void simulatePopState(String url) {
    internalPath = url;
    _subject.add(LocationChangeEvent('popstate', null, newUrl: path()));
  }

  @override
  String path([bool includeHash = false]) => internalPath;

  @override
  String prepareExternalUrl(String internal) {
    if (internal.startsWith('/') && internalBaseHref.endsWith('/')) {
      return internalBaseHref + internal.substring(1);
    }
    return internalBaseHref + internal;
  }

  @override
  void pushState(Object? ctx, String title, String path, String query) {
    // Add state change to changes array
    _stateChanges.add(ctx);
    internalTitle = title;
    final url = path + (query.isNotEmpty ? '?$query' : '');
    internalPath = url;
    urlChanges.add(prepareExternalUrl(url));
  }

  @override
  void replaceState(Object? ctx, String title, String path, String query) {
    // Reset the last index of stateChanges to the ctx (state) object
    final index = (_stateChanges.isEmpty ? 1 : _stateChanges.length) - 1;
    if (index < _stateChanges.length) {
      _stateChanges[index] = ctx;
    } else {
      _stateChanges.add(ctx);
    }
    internalTitle = title;
    final url = path + (query.isNotEmpty ? '?$query' : '');
    internalPath = url;
    urlChanges.add('replace: ${prepareExternalUrl(url)}');
  }

  @override
  void onPopState(LocationChangeListener fn) {
    _subject.listen(fn);
  }

  @override
  String getBaseHref() => internalBaseHref;

  @override
  void back() {
    if (urlChanges.isNotEmpty) {
      urlChanges.removeLast();
      if (_stateChanges.isNotEmpty) _stateChanges.removeLast();
      final nextUrl = urlChanges.isNotEmpty ? urlChanges.last : '';
      simulatePopState(nextUrl);
    }
  }

  @override
  void forward() {
    throw UnsupportedError('not implemented');
  }

  @override
  Object? getState() => _stateChanges.isEmpty ? null : _stateChanges.last;
}
