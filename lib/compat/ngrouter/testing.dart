/// AngularDart compatibility: `package:ngrouter/testing.dart` (ngrouter
/// 4.0.0-dev.3) on ngx_next.
///
/// `routerTestModule` is not provided yet: use [routerProvidersTest].
library;

export '../../src/compat/router/location/testing/mock_location_strategy.dart';
export '../../src/compat/router/route_definition.dart'
    show DeferredRouteDefinition, RedirectRouteDefinition, ComponentRouteDefinition;
export '../../src/compat/router/testing.dart' show routerProvidersTest;
