// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3
// `lib/src/location/testing/mock_location_strategy.dart` (AngularDart router).
//
// ngx_next: simulated `popstate` events are [LocationChangeEvent]s (see
// location_strategy.dart).

import 'dart:async';

import '../../../../common/location/platform_location.dart' show LocationChangeEvent;
import '../../../../core/metadata.dart' show Injectable;
import '../location_strategy.dart' show LocationStrategy;

/// A mock implementation of [LocationStrategy] that allows tests to fire
/// simulated location events.
@Injectable(providedIn: null)
class MockLocationStrategy extends LocationStrategy {
  String internalBaseHref = '/';
  String internalPath = '/';
  String internalTitle = '';
  String internalHash = '';
  List<String> urlChanges = [];

  final _subject = StreamController<LocationChangeEvent>();

  void simulatePopState(String url) {
    internalPath = url;
    _subject.add(const LocationChangeEvent('popstate', null));
  }

  @override
  String hash() => internalHash;

  @override
  String path() => internalPath;

  @override
  String prepareExternalUrl(String internal) {
    if (internal.startsWith('/') && internalBaseHref.endsWith('/')) {
      return internalBaseHref + internal.substring(1);
    }
    return internalBaseHref + internal;
  }

  @override
  void pushState(Object? state, String title, String url, String queryParams) {
    internalTitle = title;
    var internalUrl = url + (queryParams.isNotEmpty ? '?$queryParams' : '');
    internalPath = internalUrl;
    var externalUrl = prepareExternalUrl(internalUrl);
    urlChanges.add(externalUrl);
  }

  @override
  void replaceState(
      Object? state, String title, String url, String queryParams) {
    internalTitle = title;
    var fullUrl = url + (queryParams.isNotEmpty ? '?$queryParams' : '');
    internalPath = fullUrl;
    var externalUrl = prepareExternalUrl(fullUrl);
    urlChanges.add('replace: $externalUrl');
  }

  @override
  void onPopState(void Function(LocationChangeEvent event) fn) {
    _subject.stream.listen(fn);
  }

  @override
  String getBaseHref() => internalBaseHref;

  @override
  void back() {
    while (urlChanges.isNotEmpty && urlChanges.last.startsWith('replace: ')) {
      urlChanges.removeLast();
    }
    if (urlChanges.isNotEmpty) {
      urlChanges.removeLast();
      var nextUrl = urlChanges.isNotEmpty ? urlChanges.last : '';
      if (nextUrl.startsWith('replace: ')) {
        nextUrl = nextUrl.substring('replace: '.length);
      }
      simulatePopState(nextUrl);
    }
  }

  @override
  void forward() {
    throw UnimplementedError('not implemented');
  }
}
