// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/testing.dart` (AngularDart router): the
// testing providers.

import '../../core/di/injector.dart';
import 'constants.dart' show createLocation, createRouterImpl;
import 'location.dart';
import 'location/testing/mock_location_strategy.dart';
import 'router/router.dart';

/// The main [Router] providers for testing.
///
/// Add these providers to your test bed for testing your route configuration or
/// components with dependencies on the router.
///
/// ```
/// @Component(
///   selector: '...',
///   providers: [
///     routerProvidersTest,
///   ],
/// )
/// class TestComponent {}
/// ```
const List<Provider> routerProvidersTest = [
  ClassProvider(MockLocationStrategy, MockLocationStrategy.new),
  ExistingProvider(LocationStrategy, MockLocationStrategy),
  ClassProvider(Location, createLocation),
  ClassProvider(Router, createRouterImpl),
];

// TODO(compat): `routerTestModule` (`Module(provide: routerProvidersTest)`)
// needs the AngularDart `Module` of the compatibility core; use
// [routerProvidersTest].
