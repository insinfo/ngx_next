// The components of the tests of the server engine (the components of
// angular-cli/packages/angular/ssr/test/app_spec.ts and testing-utils.ts).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/ssr.dart' show Request;

/// The root component of the test applications.
@Component(selector: 'app-root', template: '<router-outlet />', imports: [RouterOutlet])
class AppComponent {}

/// Runs when the route `page-slow` is rendered (set by its test).
void Function()? slowRouteHook;

@Component(selector: 'app-home', template: 'Home works')
class HomeComponent {
  HomeComponent() {
    final data = inject<ActivatedRoute>(ActivatedRoute).snapshot.data;
    if (data['destroyApp'] == true) inject<PlatformRef>(PlatformRef).destroy();
    if (data['slow'] == true) slowRouteHook?.call();
  }
}

/// Sets the status and a header of the response, and navigates with a query
/// parameter: a redirect.
@Component(selector: 'app-redirect', template: '')
class RedirectComponent {
  RedirectComponent() {
    final responseInit = inject<ResponseInit?>(RESPONSE_INIT);
    if (responseInit != null) {
      responseInit.status = 308;
      responseInit.headers['X-Redirect-Header'] = 'custom-value';
    }
    inject<Router>(Router).navigate([], NavigationExtras(queryParams: {'filter': 'test'}));
  }
}

/// The root component of the route extraction tests that must not be
/// bootstrapped.
@Component(selector: 'app-root', template: '')
class ThrowingRootComponent {
  ThrowingRootComponent() {
    throw StateError('RootComponent should not be bootstrapped.');
  }
}

/// Reads the host headers of the request (the validation of the headers
/// runs when they are read; app-engine_spec.ts).
@Component(selector: 'app-home', template: 'Home works')
class TestHomeComponent {
  TestHomeComponent() {
    final request = inject<Object?>(REQUEST) as Request?;
    request?.headers.get('host');
    request?.headers.get('x-forwarded-host');
  }
}

// The pages of the locales `it` and `en` (createEntryPoint of
// app-engine_spec.ts).

@Component(selector: 'app-home-it', template: 'Home works IT')
class HomeItComponent {}

@Component(selector: 'app-ssr-it', template: 'SSR works IT')
class SsrItComponent {}

@Component(selector: 'app-ssg-it', template: 'SSG works IT')
class SsgItComponent {}

@Component(selector: 'app-home-en', template: 'Home works EN')
class HomeEnComponent {}

@Component(selector: 'app-ssr-en', template: 'SSR works EN')
class SsrEnComponent {}

@Component(selector: 'app-ssg-en', template: 'SSG works EN')
class SsgEnComponent {}
