// CSP_NONCE (angular/packages/core/src/application/application_tokens.ts):
// provided explicitly or read from the `ngCspNonce` attribute.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/platform/server/html_document.dart';
import 'package:ngx_next/src/platform/server/server_dom_adapter.dart';
import 'package:test/test.dart';

String? nonceFor(String html, [List<Object> providers = const []]) {
  final injector = EnvironmentInjector(
      [ValueProvider(DomAdapter, ServerDomAdapter(parseDocument(html))), ...providers], Injector.nullInjector,
      scopes: {'root'});
  return injector.get<String?>(CSP_NONCE);
}

void main() {
  test('reads the nonce from the ngCspNonce attribute of the root node', () {
    expect(nonceFor('<html><body><app-root ngCspNonce="abc123"></app-root></body></html>'), 'abc123');
  });

  test('is null without the attribute, or when it is empty', () {
    expect(nonceFor('<html><body><app-root></app-root></body></html>'), isNull);
    expect(nonceFor('<html><body><app-root ngCspNonce=""></app-root></body></html>'), isNull);
  });

  test('an explicit provider wins', () {
    expect(
        nonceFor('<html><body><app-root ngCspNonce="abc"></app-root></body></html>',
            [const ValueProvider(CSP_NONCE, 'explicit')]),
        'explicit');
  });

  test('is null without a DomAdapter', () {
    final injector = EnvironmentInjector(const [], Injector.nullInjector, scopes: {'root'});
    expect(injector.get<String?>(CSP_NONCE), isNull);
  });
}
