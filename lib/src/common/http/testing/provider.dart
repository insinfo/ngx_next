// Port of angular/packages/common/http/testing/src/provider.ts.
import '../../../core/di/injector.dart';
import '../backend.dart';
import '../interceptor.dart';
import 'api.dart';
import 'backend.dart';

/// Replaces the [HttpBackend] with the [HttpClientTestingBackend] and
/// provides the [HttpTestingController]. Requests then no longer contribute
/// to application stability.
///
/// Use it after `provideHttpClient()`:
///
/// ```dart
/// final injector = EnvironmentInjector([
///   provideHttpClient(),
///   provideHttpClientTesting(),
/// ], Injector.nullInjector, scopes: {'root'});
/// final controller = injector.get<HttpTestingController>(HttpTestingController);
/// ```
List<Object> provideHttpClientTesting() {
  return const [
    ClassProvider(HttpClientTestingBackend, HttpClientTestingBackend.new),
    ExistingProvider(HttpBackend, HttpClientTestingBackend),
    ExistingProvider(HttpTestingController, HttpClientTestingBackend),
    ValueProvider(REQUESTS_CONTRIBUTE_TO_STABILITY, false),
  ];
}
