import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/runtime.dart' as ngx;
import 'package:ngx_next/server.dart';
import 'package:ngx_next/src/common/http/body_parser.dart' show HTTP_FETCH_MAX_RESPONSE_SIZE;
import 'package:test/test.dart';

const _shell = '<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Shell</title></head>'
    '<body><app-root>loading…</app-root></body></html>';

const _platformToken = InjectionToken<Object>('platformToken');
const _productKey = StateKey<Map<String, Object?>>('product');

class ProductPage implements OnInit {
  final seo = inject<Seo>(Seo);
  final state = inject<TransferState>(TransferState);
  final tasks = inject<PendingTasks>(PendingTasks);
  final name = signal('…');

  @override
  void ngOnInit() {
    // Simulates an HTTP call: SSR must wait for it.
    tasks.run(() async {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      name.set('Café & <Co>');
      state.set(_productKey, {'name': name()});
      seo.setPage(
        pageTitle: 'Café | Shop',
        description: 'Best "coffee"',
        canonicalUrl: 'https://shop.example/cafe',
      );
      seo.setJsonLd('ld-product', {'@type': 'Product', 'name': name()});
    });
  }
}

final class _ProductView extends ngx.ComponentView<ProductPage> {
  _ProductView(super.ref);
  late Object _t;
  Object? _b0 = ngx.unset;

  @override
  void createView() {
    final h1 = renderer.createElement('h1');
    renderer.appendChild(hostElement, h1);
    _t = renderer.createText('');
    renderer.appendChild(h1, _t);
  }

  @override
  void updateView() {
    final v = ngx.str(ctx.name());
    if (ngx.bindingUpdated(_b0, v)) {
      _b0 = v;
      renderer.setValue(_t, v);
    }
    ref.ngDoCheckHooks();
  }
}

final productDef = ComponentDef<ProductPage>(
  type: ProductPage,
  selector: 'app-root',
  factory: ProductPage.new,
  template: _ProductView.new,
);

void main() {
  test('renderApplication waits for stability and serializes SEO + state', () async {
    final html = await renderApplication(productDef, document: _shell, url: '/cafe');
    expect(html, startsWith('<!doctype html><html lang="en"><head>'));
    expect(html, contains('<title>Café | Shop</title>'));
    expect(html, contains('<meta name="description" content="Best &quot;coffee&quot;">'));
    expect(html, contains('<link rel="canonical" href="https://shop.example/cafe">'));
    expect(html, contains('<meta property="og:url" content="https://shop.example/cafe">'));
    expect(html, contains('<app-root ng-server-context="ssr"><h1>Café &amp; &lt;Co&gt;</h1></app-root>'));
    expect(html, contains('"@type":"Product"'));
    expect(html, contains('<script id="ng-state" type="application/json">{"product":{"name":"Café & \\u003CCo>"}}</script>'));
    expect(html, isNot(contains('loading…')));
  });

  test('the application reads the request and sets the response', () async {
    final response = ResponseInit();
    final request = Object();
    final seen = <Object?>[];
    final html = await renderApplication(
      productDef,
      document: _shell,
      request: request,
      requestContext: {'user': 1},
      responseInit: response,
      platformProviders: [
        FactoryProvider(_platformToken, () => inject<PlatformState>(PlatformState).getDocument()),
      ],
      providers: [
        FactoryProvider(BEFORE_APP_SERIALIZED, () {
          final state = inject<PlatformState>(PlatformState);
          seen.addAll([inject<Object?>(REQUEST), inject<Object?>(REQUEST_CONTEXT)]);
          inject<ResponseInit?>(RESPONSE_INIT)!
            ..status = 404
            ..headers['x-a'] = 'b';
          expect(inject<Object?>(_platformToken), same(state.getDocument()));
          return () => seen.add(state.renderToString());
        }, multi: true),
      ],
    );
    expect(seen.take(2), [same(request), {'user': 1}]);
    expect(seen[2], contains('<h1>Café &amp; &lt;Co&gt;</h1>'));
    expect(html, contains('<h1>Café &amp; &lt;Co&gt;</h1>'));
    expect(response.status, 404);
    expect(response.headers, {'x-a': 'b'});
  });

  test('the request tokens are null when not given', () async {
    final seen = <Object?>[];
    await renderApplication(productDef, document: _shell, providers: [
      ...provideServerRendering(maxResponseBodySize: 10),
      FactoryProvider(BEFORE_APP_SERIALIZED, () {
        seen.addAll([
          inject<Object?>(REQUEST),
          inject<Object?>(REQUEST_CONTEXT),
          inject<ResponseInit?>(RESPONSE_INIT),
          inject<int?>(HTTP_FETCH_MAX_RESPONSE_SIZE),
        ]);
        return () {};
      }, multi: true),
    ]);
    expect(seen, [null, null, null, 10]);
  });

  test('concurrent renders are isolated', () async {
    final results = await Future.wait([
      for (var i = 0; i < 20; i++) renderApplication(productDef, document: _shell, url: '/p$i'),
    ]);
    for (final r in results) {
      expect('<title>'.allMatches(r).length, 1);
      expect(r, contains('<h1>Café &amp; &lt;Co&gt;</h1>'));
    }
  });

  test('absolute URLs require allowedHosts', () async {
    expect(() => validateAllowedHosts('https://evil.com/', null), throwsA(isA<HostNotAllowedError>()));
    validateAllowedHosts('https://app.example.com/', ['*.example.com']);
    expect(isHostAllowed('a.example.com', {'*.example.com:443'}, '443'), isTrue);
    expect(isHostAllowed('a.example.com', {'*.example.com:443'}, '80'), isFalse);
  });
}
