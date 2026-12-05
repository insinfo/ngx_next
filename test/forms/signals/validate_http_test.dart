// validateHttp (Angular has no node spec for it; it is exercised through
// httpResource with the HTTP testing backend).
import 'package:ngx_next/src/common/http/provider.dart';
import 'package:ngx_next/src/common/http/testing/api.dart';
import 'package:ngx_next/src/common/http/testing/provider.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

void main() {
  test('validateHttp maps the response to errors', () async {
    final injector = EnvironmentInjector([provideHttpClient(), provideHttpClientTesting()], Injector.nullInjector,
        scopes: const {'root'});
    final backend = injector.get<HttpTestingController>(HttpTestingController);
    final f = form(signal('taken'), (p) {
      validateHttp<String, Object?>(
        p,
        HttpValidatorOptions(
          request: (ctx) => '/check?name=${ctx.value()}',
          onSuccess: (res, ctx) => (res as Map)['available'] == true ? null : ValidationError('taken'),
          onError: (e, ctx) => ValidationError('network'),
        ),
      );
    }, opts(injector: injector));
    expect(f().pending(), isTrue);
    await whenStable();
    backend.expectOne('/check?name=taken').flush({'available': false});
    await whenStable();
    expect(f().pending(), isFalse);
    expect(f().errors().map((e) => e.kind), ['taken']);

    f().value.set('free');
    await whenStable();
    backend.expectOne('/check?name=free').flush({'available': true});
    await whenStable();
    expect(f().valid(), isTrue);
    backend.verify();
  });
}
