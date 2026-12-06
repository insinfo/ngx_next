// Shared helpers of the http tests (not a test suite itself).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/http.dart';
import 'package:ngx_next/http_testing.dart';

/// A root environment injector with [providers] (on the browser platform
/// unless [platformId] says otherwise). Like an application's root injector
/// it also has the `platform` scope (PlatformLocation).
EnvironmentInjector createInjector(List<Object> providers, {String platformId = 'browser'}) => EnvironmentInjector(
      [ValueProvider(PLATFORM_ID, platformId), ...providers],
      Injector.nullInjector,
      scopes: {'root', 'platform'},
    );

/// `provideHttpClient(features)` + `provideHttpClientTesting()`.
({EnvironmentInjector injector, HttpClient client, HttpTestingController backend}) setUpHttpTesting(
    [List<HttpFeature> features = const [], List<Object> extra = const [], String platformId = 'browser']) {
  final injector =
      createInjector([provideHttpClient(features), provideHttpClientTesting(), ...extra], platformId: platformId);
  return (
    injector: injector,
    client: injector.get<HttpClient>(HttpClient),
    backend: injector.get<HttpTestingController>(HttpTestingController),
  );
}
