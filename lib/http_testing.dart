/// Testing utilities of `package:ngx_next/http.dart` (port of
/// `@angular/common/http/testing`).
///
/// ```dart
/// final injector = EnvironmentInjector(
///     [provideHttpClient(), provideHttpClientTesting()], Injector.nullInjector,
///     scopes: {'root'});
/// final http = injector.get<HttpClient>(HttpClient);
/// final controller = injector.get<HttpTestingController>(HttpTestingController);
///
/// final result = http.get<Object?>('/api').first;
/// controller.expectOne('/api').flush({'ok': true});
/// expect(await result, {'ok': true});
/// controller.verify();
/// ```
library;

export 'src/common/http/testing/api.dart';
export 'src/common/http/testing/backend.dart';
export 'src/common/http/testing/provider.dart';
export 'src/common/http/testing/request.dart';
