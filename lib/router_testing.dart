/// Testing utilities of the router (port of `@angular/router/testing`) and of
/// the `Location` services (port of `@angular/common/testing`).
///
/// ```dart
/// TestBed.configureTestingModule(providers: [provideRouter(routes)]);
/// final harness = await RouterTestingHarness.create();
/// final page = await harness.navigateByUrl<UserPage>('/users/1');
/// expect(page.id(), '1');
/// ```
library;

export 'src/common/location/testing/testing.dart';
export 'src/router/testing/router_testing_harness.dart' show RouterTestingHarness;
