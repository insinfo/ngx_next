// Port of ngrouter 4.0.0-dev.3 `test/navigate_by_url_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
//
// ngx_next: a recording [Router] replaces the mockito mock.
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/src/compat/router/router/router_impl.dart';
import 'package:ngx_next/src/third_party/collection/collection.dart' show MapEquality;
import 'package:test/test.dart';

void main() {
  group('navigateByUrl', () {
    late RecordingRouter mockRouter;
    late Router router;

    setUp(() {
      mockRouter = RecordingRouter();
      router = DelegatingRouter(mockRouter);
    });

    test('invokes navigate', () {
      router.navigateByUrl('/to/path');
      expect(mockRouter.paths, ['/to/path']);
      expect(mockRouter.params.single, navigationParams());
    });

    test('invokes navigate with query parameters', () {
      router.navigateByUrl('/to/path?q=hello%20world');
      expect(mockRouter.paths, ['/to/path']);
      expect(mockRouter.params.single, navigationParams(queryParameters: {'q': 'hello world'}));
    });

    test('invokes navigate with fragment identifier', () {
      router.navigateByUrl('/to/path#with-fragment');
      expect(mockRouter.paths, ['/to/path']);
      expect(mockRouter.params.single, navigationParams(fragment: 'with-fragment'));
    });

    test('invokes navigate with reload', () {
      router.navigateByUrl('/to/path', reload: true);
      expect(mockRouter.paths, ['/to/path']);
      expect(mockRouter.params.single, navigationParams(reload: true));
    });

    test('invokes navigate with replace', () {
      router.navigateByUrl('/to/path', replace: true);
      expect(mockRouter.paths, ['/to/path']);
      expect(mockRouter.params.single, navigationParams(replace: true));
    });
  });
}

/// Records the [navigate] calls.
class RecordingRouter implements Router {
  final paths = <String>[];
  final params = <NavigationParams?>[];

  @override
  Future<NavigationResult> navigate(String path, [NavigationParams? navigationParams]) {
    paths.add(path);
    params.add(navigationParams);
    return Future.value(NavigationResult.success);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class DelegatingRouter extends RouterImpl {
  final Router _delegate;

  DelegatingRouter(this._delegate) : super(Location(MockLocationStrategy()), null);

  @override
  Future<NavigationResult> navigate(
    String path, [
    NavigationParams? navigationParams,
  ]) =>
      _delegate.navigate(path, navigationParams);
}

Matcher navigationParams({
  Map<String, String> queryParameters = const {},
  String fragment = '',
  bool reload = false,
  bool replace = false,
}) =>
    NavigationParamsMatcher(NavigationParams(
      queryParameters: queryParameters,
      fragment: fragment,
      reload: reload,
      replace: replace,
    ));

class NavigationParamsMatcher extends Matcher {
  final NavigationParams navigationParams;

  NavigationParamsMatcher(this.navigationParams);

  @override
  bool matches(Object? item, Map<Object?, Object?> matchState) {
    return item is NavigationParams &&
        const MapEquality<String, String>().equals(item.queryParameters, navigationParams.queryParameters) &&
        item.fragment == navigationParams.fragment &&
        item.reload == navigationParams.reload &&
        item.replace == navigationParams.replace &&
        item.updateUrl == navigationParams.updateUrl;
  }

  @override
  Description describe(Description description) {
    return _describeNavigationParams(description.add('NavigationParams with '), navigationParams);
  }

  @override
  Description describeMismatch(
    Object? item,
    Description mismatchDescription,
    Map<Object?, Object?> matchState,
    bool verbose,
  ) {
    if (item is NavigationParams) {
      return _describeNavigationParams(mismatchDescription.add('has '), item);
    }
    return super.describeMismatch(item, mismatchDescription, matchState, verbose);
  }

  Description _describeNavigationParams(
    Description description,
    NavigationParams navigationParams,
  ) {
    return description
        .add('{ queryParameters: ')
        .addDescriptionOf(navigationParams.queryParameters)
        .add(', fragment: ')
        .addDescriptionOf(navigationParams.fragment)
        .add(', reload: ')
        .addDescriptionOf(navigationParams.reload)
        .add(', replace: ')
        .addDescriptionOf(navigationParams.replace)
        .add(', updateUrl: ')
        .addDescriptionOf(navigationParams.updateUrl)
        .add('}');
  }
}
